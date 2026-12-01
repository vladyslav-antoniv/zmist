import Foundation
import GRDB
import PDFKit

extension IngestionPipeline {
    func run(_ step: IngestionStep, file: Material) async throws {
        guard let fileId = file.id else { return }
        switch step {
        case .copied, .registered: return
        case .textExtracted: try await extractText(file, fileId: fileId)
        case .wordIndexed: try await indexWords(file, fileId: fileId)
        case .visualPagesDetected: try await detectVisualPages(file, fileId: fileId)
        case .described: try await describeVisualPages(file, fileId: fileId)
        case .counted: try await countTokens(file, fileId: fileId)
        case .mapped: try await writeMap(file, fileId: fileId)
        case .embedded: try await embedChunks(fileId: fileId)
        }
    }

    /// Pasted text has no file on disk: its pages are written at once.
    func storePastedText(_ text: String, fileId: Int64) async throws {
        try await replacePages(PlainTextExtractor.pages(from: text), fileId: fileId)
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "UPDATE files SET completed_step = ? WHERE id = ?", arguments: [IngestionStep.textExtracted.rawValue, fileId])
        }
    }

    // MARK: Step 3

    private func extractText(_ file: Material, fileId: Int64) async throws {
        let extraction = try FormatRegistry.extractor(for: file.format).extract(from: dependencies.folders.url(file.storedPath))
        guard !extraction.pages.isEmpty else { throw IngestionError.empty }
        try await replacePages(extraction.pages, fileId: fileId)
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "UPDATE files SET table_row_count = ? WHERE id = ?", arguments: [extraction.tableRowCount, fileId])
        }
    }

    private func replacePages(_ pages: [ExtractedPage], fileId: Int64) async throws {
        var images: [(Int, EncodedImage)] = []
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "DELETE FROM pages WHERE file_id = ?", arguments: [fileId])
            for page in pages {
                var row = Page(fileId: fileId, number: page.number, section: page.section, text: page.text, isVisual: page.image != nil)
                try row.insert(db)
            }
        }
        for page in pages { if let image = page.image { images.append((page.number, image)) } }
        for (number, image) in images {
            let path = dependencies.folders.pageImagePath(fileId: fileId, page: number)
            try dependencies.folders.write(image.jpeg, to: path)
            try await dependencies.database.writer.write { db in
                try db.execute(sql: "UPDATE pages SET image_path = ? WHERE file_id = ? AND number = ?", arguments: [path, fileId, number])
            }
        }
    }

    // MARK: Step 4 — from here the file is usable

    private func indexWords(_ file: Material, fileId: Int64) async throws {
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "DELETE FROM chunks WHERE page_id IN (SELECT id FROM pages WHERE file_id = ?)", arguments: [fileId])
            for page in try Page.filter(Column("file_id") == fileId).fetchAll(db) {
                for (ordinal, chunk) in Chunker.chunks(of: page, fileName: file.name).enumerated() {
                    var row = Chunk(pageId: page.id ?? 0, ordinal: ordinal, header: chunk.header, text: chunk.text)
                    try row.insert(db)
                }
            }
        }
    }

    // MARK: Step 5

    private func detectVisualPages(_ file: Material, fileId: Int64) async throws {
        guard file.format == .pdf else { return }
        let document = try PDFExtractor.open(dependencies.folders.url(file.storedPath))
        let pages = try await MaterialRepository(database: dependencies.database).pages(fileId: fileId)
        for page in pages {
            guard let pdfPage = document.page(at: page.number - 1) else { continue }
            let visual = VisualPageDetector.isVisual(textCharacters: page.text.count, shapes: VisualPageDetector.inkShapes(of: pdfPage),
                                                     pageSize: pdfPage.bounds(for: .mediaBox).size)
            guard visual else { continue }
            let path = dependencies.folders.pageImagePath(fileId: fileId, page: page.number)
            try dependencies.folders.write(try VisualPageDetector.render(pdfPage).jpeg, to: path)
            try await dependencies.database.writer.write { db in
                try db.execute(sql: "UPDATE pages SET is_visual = 1, image_path = ? WHERE id = ?", arguments: [path, page.id])
            }
        }
    }

    // MARK: Step 6 — paid, 8 in parallel

    private func describeVisualPages(_ file: Material, fileId: Int64) async throws {
        let pages = try await MaterialRepository(database: dependencies.database).pages(fileId: fileId)
        let waiting = pages.filter { $0.isVisual && $0.description == nil && $0.imagePath != nil }
        let estimate = PreparationEstimate.descriptions(count: waiting.count)
            + PreparationEstimate.map(characters: pages.reduce(0) { $0 + $1.text.count })
        if estimate > Budgets.preparationConfirmAbove, await !dependencies.approval.approve(fileName: file.name, estimatedCost: estimate) {
            try await skipPaidSteps(file, fileId: fileId)
            return
        }
        guard !waiting.isEmpty else { return }
        let folders = dependencies.folders
        let describer = dependencies.describer
        let database = dependencies.database
        try await withThrowingTaskGroup(of: Void.self) { group in
            var running = 0
            for page in waiting {
                if running == Budgets.descriptionParallelRequests {
                    try await group.next()
                    running -= 1
                }
                running += 1
                group.addTask {
                    let data = try Data(contentsOf: folders.url(page.imagePath ?? ""))
                    let image = try ImageEncoding.cgImage(from: data)
                    let encoded = EncodedImage(jpeg: data, pixelWidth: image.width, pixelHeight: image.height)
                    let isScan = page.text.count < Budgets.visualPageMinTextCharacters && file.format == .pdf
                    let extracted = ExtractedPage(number: page.number, section: page.section, text: page.text)
                    let description = try await describer.describe(page: extracted, image: encoded, isScan: isScan, fileId: fileId)
                    try await database.writer.write { db in
                        try db.execute(sql: "UPDATE pages SET description = ? WHERE id = ?", arguments: [description, page.id])
                    }
                }
            }
            try await group.waitForAll()
        }
    }

    /// The user declined the paid steps: no descriptions and an empty map.
    /// The text stays searchable.
    private func skipPaidSteps(_ file: Material, fileId: Int64) async throws {
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "UPDATE pages SET description = '' WHERE file_id = ? AND is_visual = 1 AND description IS NULL", arguments: [fileId])
            try db.execute(sql: "DELETE FROM maps WHERE file_id = ?", arguments: [fileId])
            try FileMap(fileId: fileId, fileLine: file.name, sectionLines: "", pageLines: "").insert(db)
            try db.execute(sql: "UPDATE files SET completed_step = ? WHERE id = ?", arguments: [IngestionStep.described.rawValue, fileId])
        }
    }

    // MARK: Step 7 — free

    /// The file's weight comes from `count_tokens` (1.0 spec §7.3); a page's
    /// share follows its characters, so pages add up to the counted total.
    private func countTokens(_ file: Material, fileId: Int64) async throws {
        let pages = try await MaterialRepository(database: dependencies.database).pages(fileId: fileId)
        var weights: [Int64: Int] = [:]
        for group in stride(from: 0, to: pages.count, by: Budgets.pagesPerCountRequest).map({ Array(pages[$0..<min($0 + Budgets.pagesPerCountRequest, pages.count)]) }) {
            let texts = group.map(Self.readableText)
            let request = ClaudeRequest(purpose: .fileMap, model: .haiku, maxTokens: 1, system: [],
                                        messages: [ClaudeMessage(role: .user, content: [.text(texts.joined(separator: "\n\n"))])])
            let counted = try await dependencies.counter.countTokens(request)
            let characters = max(1, texts.reduce(0) { $0 + $1.count })
            for (page, text) in zip(group, texts) { weights[page.id ?? 0] = counted * text.count / characters }
        }
        let counted = weights
        try await dependencies.database.writer.write { db in
            for (pageId, weight) in counted {
                try db.execute(sql: "UPDATE pages SET weight_tokens = ? WHERE id = ?", arguments: [weight, pageId])
            }
            try db.execute(sql: "UPDATE files SET weight_tokens = (SELECT COALESCE(SUM(weight_tokens), 0) FROM pages WHERE file_id = ? AND enabled = 1) WHERE id = ?",
                           arguments: [fileId, fileId])
        }
    }

    /// What the quick model reads for a page: its text, and for a visual
    /// page the description instead of the image (1.0 spec §4.1).
    static func readableText(_ page: Page) -> String {
        [page.text, page.description.map { "Picture: " + $0 } ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Step 8 — paid

    private func writeMap(_ file: Material, fileId: Int64) async throws {
        if try await MaterialRepository(database: dependencies.database).map(fileId: fileId) != nil { return }
        let pages = try await MaterialRepository(database: dependencies.database).pages(fileId: fileId)
        let map = try await dependencies.mapWriter.writeMap(fileName: file.name, pages: pages, fileId: fileId)
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "DELETE FROM maps WHERE file_id = ?", arguments: [fileId])
            try map.insert(db)
        }
    }

    // MARK: Step 9

    private func embedChunks(fileId: Int64) async throws {
        let chunks = try await dependencies.database.writer.read { db in
            try Chunk.fetchAll(db, sql: """
                SELECT chunks.* FROM chunks JOIN pages ON pages.id = chunks.page_id
                WHERE pages.file_id = ? AND chunks.id NOT IN (SELECT chunk_id FROM chunk_vectors)
                """, arguments: [fileId])
        }
        for start in stride(from: 0, to: chunks.count, by: Budgets.embeddingBatch) {
            let batch = Array(chunks[start..<min(start + Budgets.embeddingBatch, chunks.count)])
            let vectors = try await dependencies.embedder.embed(batch.map { $0.header + "\n" + $0.text })
            try await dependencies.database.writer.write { db in
                for (chunk, vector) in zip(batch, vectors) {
                    try db.execute(sql: "INSERT INTO chunk_vectors(chunk_id, embedding) VALUES (?, ?)",
                                   arguments: [chunk.id, VectorBlob.data(vector)])
                }
            }
        }
    }
}

enum VectorBlob {
    static func data(_ vector: [Float]) -> Data {
        vector.withUnsafeBufferPointer { Data(buffer: $0) }
    }
}

/// What preparation will cost before it is paid (1.0 spec §3.3).
enum PreparationEstimate {
    static func descriptions(count: Int) -> Money {
        Pricing.price(of: TokenUsage(inputTokens: Budgets.descriptionEstimateInputTokens * count,
                                     outputTokens: Budgets.descriptionEstimateOutputTokens * count), model: .haiku)
    }

    static func map(characters: Int) -> Money {
        Pricing.price(of: TokenUsage(inputTokens: characters / Budgets.conservativeCharactersPerToken), model: .haiku)
    }
}

extension IngestionPipeline {
    /// "Fix" on screen 21: the user's own description replaces Haiku's.
    public func updateDescription(pageId: Int64, text: String) async throws {
        let fileId = try await dependencies.database.writer.write { db -> Int64? in
            try db.execute(sql: "UPDATE pages SET description = ? WHERE id = ?", arguments: [text, pageId])
            return try Int64.fetchOne(db, sql: "SELECT file_id FROM pages WHERE id = ?", arguments: [pageId])
        }
        if let fileId { try await reweigh(fileId: fileId) }
    }

    /// "Describe again" on screen 21: one more paid description.
    public func redescribe(pageId: Int64) async throws {
        guard let (page, file) = try await dependencies.database.writer.read({ db -> (Page, Material)? in
            guard let page = try Page.fetchOne(db, key: pageId), let file = try Material.fetchOne(db, key: page.fileId) else { return nil }
            return (page, file)
        }), let path = page.imagePath, let fileId = file.id else { return }
        let data = try Data(contentsOf: dependencies.folders.url(path))
        let image = try ImageEncoding.cgImage(from: data)
        let description = try await dependencies.describer.describe(
            page: ExtractedPage(number: page.number, section: page.section, text: page.text),
            image: EncodedImage(jpeg: data, pixelWidth: image.width, pixelHeight: image.height),
            isScan: page.text.count < Budgets.visualPageMinTextCharacters && file.format == .pdf, fileId: fileId
        )
        try await updateDescription(pageId: pageId, text: description)
    }

    /// A description changed: the file's weight is counted again (free) and
    /// modes are re-planned.
    private func reweigh(fileId: Int64) async throws {
        guard let file = try await loadFile(fileId) else { return }
        try await run(.counted, file: file)
        try await run(.wordIndexed, file: file)
        try await dependencies.database.writer.write { db in
            try db.execute(sql: "DELETE FROM chunk_vectors WHERE chunk_id NOT IN (SELECT id FROM chunks)")
        }
        try await run(.embedded, file: file)
        if let spaceId = file.spaceId { try await MaterialRepository(database: dependencies.database).replanModes(spaceId: spaceId) }
    }
}
