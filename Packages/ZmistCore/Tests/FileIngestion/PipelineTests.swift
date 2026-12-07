import Foundation
import GRDB
import Testing
@testable import ZmistCore

struct PipelineTests {
    private func pdfWithADiagram(_ folder: URL) throws -> URL {
        try FixtureFactory.pdf([
            .init(text: FixtureFactory.prose(1, paragraphs: 6)),
            .init(text: FixtureFactory.prose(2, paragraphs: 2), drawing: .diagram),
            .init(text: "", drawing: .photo),
        ], in: folder)
    }

    @Test func aPDFGoesThroughEveryStep() async throws {
        let (pipeline, database, fake, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let outcome = try await pipeline.add(.file(try pdfWithADiagram(try FixtureFactory.folder())), owner: .space(spaceId))
        guard case .added(let fileId) = outcome else { Issue.record("not added"); return }
        let (file, pages, chunks, vectors, map) = try await database.writer.read { db in
            (try Material.fetchOne(db, key: fileId), try Page.filter(Column("file_id") == fileId).order(Column("number")).fetchAll(db),
             try Chunk.fetchCount(db), try Int.fetchOne(db, sql: "SELECT count(*) FROM chunk_vectors") ?? 0, try FileMap.fetchOne(db, key: fileId))
        }
        #expect(file?.status == .ready)
        #expect(file?.completedStep == IngestionStep.embedded.rawValue)
        #expect(pages.map(\.isVisual) == [false, true, true])
        #expect(pages[1].description?.hasPrefix("Схема") == true)
        #expect(pages[2].description?.hasPrefix("Скан") == true)
        #expect(file?.weightTokens == pages.compactMap(\.weightTokens).reduce(0, +))
        #expect((file?.weightTokens ?? 0) > 0)
        #expect(chunks > 0 && vectors == chunks)
        #expect(map != nil)
        #expect(fake.describeCalls == 2)
        #expect(file?.mode == .readsInFull)
    }

    @Test func theSameFileTwiceProcessesNothing() async throws {
        let (pipeline, database, fake, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let url = try pdfWithADiagram(try FixtureFactory.folder())
        let first = try await pipeline.add(.file(url), owner: .space(spaceId))
        let second = try await pipeline.add(.file(url), owner: .space(spaceId))
        guard case .added(let id) = first else { Issue.record("not added"); return }
        #expect(second == .alreadyPresent(fileId: id))
        #expect(fake.describeCalls == 2)
        #expect(fake.mapCalls == 1)
    }

    @Test func resumingAfterARestartPaysNothingTwiceAndDuplicatesNothing() async throws {
        let (pipeline, database, fake, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        guard case .added(let fileId) = try await pipeline.add(.file(try pdfWithADiagram(try FixtureFactory.folder())), owner: .space(spaceId)) else { return }
        let before = try await database.writer.read { db in (try Chunk.fetchCount(db), try Int.fetchOne(db, sql: "SELECT count(*) FROM chunk_vectors") ?? 0) }
        // The app was killed after step 5 the first time.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE files SET status = 'processing', completed_step = ? WHERE id = ?", arguments: [IngestionStep.visualPagesDetected.rawValue, fileId])
        }
        try await pipeline.resumeUnfinished()
        let after = try await database.writer.read { db in (try Chunk.fetchCount(db), try Int.fetchOne(db, sql: "SELECT count(*) FROM chunk_vectors") ?? 0) }
        #expect(after == before)
        #expect(fake.describeCalls == 2)
        #expect(fake.mapCalls == 1)
        let status = try await database.writer.read { db in try Material.fetchOne(db, key: fileId)?.status }
        #expect(status == .ready)
    }

    @Test func deletingAFileRemovesTheCopyAndThePageImages() async throws {
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        guard case .added(let fileId) = try await pipeline.add(.file(try pdfWithADiagram(try FixtureFactory.folder())), owner: .space(spaceId)) else { return }
        let (copy, images) = try await database.writer.read { db in
            (try Material.fetchOne(db, key: fileId)?.storedPath ?? "", try String.fetchAll(db, sql: "SELECT image_path FROM pages WHERE image_path IS NOT NULL"))
        }
        #expect(images.count == 2)
        try await pipeline.delete(fileId: fileId)
        #expect(!FileManager.default.fileExists(atPath: folders.url(copy).path))
        #expect(images.allSatisfy { !FileManager.default.fileExists(atPath: folders.url($0).path) })
        let left = try await database.writer.read { db in try Page.fetchCount(db) + Chunk.fetchCount(db) + FileMap.fetchCount(db) }
        #expect(left == 0)
    }

    @Test func deletingAFileKeepsTheCopyAnotherOwnerStillUses() async throws {
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let pdf = try FixtureFactory.pdf([.init(text: FixtureFactory.prose(1))], in: try FixtureFactory.folder())
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: spaceId, topic: "", at: Date(), recordOnly: false)
        guard case .added(let spaceFile) = try await pipeline.add(.file(pdf), owner: .space(spaceId)),
              case .added(let conversationFile) = try await pipeline.add(.file(pdf), owner: .conversation(conversation.id!)) else {
            Issue.record("both owners should get the file")
            return
        }
        let copy = try #require(try await database.writer.read { db in try Material.fetchOne(db, key: spaceFile)?.storedPath })
        try await pipeline.delete(fileId: conversationFile)
        #expect(FileManager.default.fileExists(atPath: folders.url(copy).path))
        try await pipeline.delete(fileId: spaceFile)
        #expect(!FileManager.default.fileExists(atPath: folders.url(copy).path))
    }

    @Test func pastedTextHasNoFileOnDisk() async throws {
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        guard case .added(let fileId) = try await pipeline.add(.pastedText(name: "Нотатки", text: FixtureFactory.prose(3)), owner: .space(spaceId)) else { return }
        let file = try await database.writer.read { db in try Material.fetchOne(db, key: fileId) }
        #expect(file?.format == .pastedText)
        #expect(file?.storedPath == "")
        #expect(file?.status == .ready)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: folders.url("files").path))?.isEmpty ?? true)
    }

    @Test func aDeclinedPreparationSkipsThePaidStepsButKeepsTheTextSearchable() async throws {
        let (pipeline, database, fake, _) = try PipelineHarness.make(approval: Declining())
        let spaceId = try await PipelineHarness.space(database)
        // About 1.2 million characters: mapping it is estimated above $0.10.
        let book = (1...4_000).map { FixtureFactory.prose($0, paragraphs: 1) + String(repeating: " далі", count: 40) }.joined(separator: "\n\n")
        #expect(PreparationEstimate.map(characters: book.count) > Budgets.preparationConfirmAbove)
        guard case .added(let fileId) = try await pipeline.add(.pastedText(name: "Підручник", text: book), owner: .space(spaceId)) else { return }
        #expect(fake.mapCalls == 0)
        let index = SearchIndex(database: database, embedder: HashingEmbedder())
        #expect(try await index.search("акумулятора", fileIds: [fileId], limit: 1).count == 1)
    }

    @Test func anUnsupportedFileIsRefusedBeforeAnythingIsStored() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let url = try FixtureFactory.write("not a video", in: try FixtureFactory.folder(), name: "talk.mp4")
        await #expect(throws: IngestionError.self) { _ = try await pipeline.add(.file(url), owner: .space(spaceId)) }
        #expect(try await database.writer.read { db in try Material.fetchCount(db) } == 0)
    }

    @Test func aPasswordProtectedPDFFailsWithAdvice() async throws {
        #expect(IngestionPipeline.describe(IngestionError.passwordProtected).contains("password"))
    }
}

struct PipelineProgressTests {
    @Test func listenersHearTheEndOfAFileThatFailedAtItsFirstStep() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let updates = await pipeline.updates()
        let heard = EventLog<IngestionProgress>()
        let listener = Task {
            for await progress in updates { heard.append(progress) }
        }
        let url = try FixtureFactory.write("not a pdf", in: try FixtureFactory.folder(), name: "broken.pdf")
        guard case .added(let fileId) = try await pipeline.add(.file(url), owner: .space(spaceId)) else {
            Issue.record("the file was not registered")
            return
        }
        await waitUntil { !heard.all.isEmpty }
        listener.cancel()
        let status = try await database.writer.read { db in try Material.fetchOne(db, key: fileId)?.status }
        #expect(status == .failed)
        #expect(heard.all == [IngestionProgress(fileId: fileId, step: .embedded)])
    }
}

struct SearchIndexTests {
    @Test func aWordInAnotherUkrainianCaseIsFound() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        let text = "# Живлення\nАкумулятор живить метеостанцію.\n\n# Корпус\nКорпус захищає плату від вологи."
        guard case .added(let fileId) = try await pipeline.add(.file(try FixtureFactory.write(text, in: try FixtureFactory.folder(), name: "n.md")), owner: .space(spaceId)) else { return }
        let index = SearchIndex(database: database, embedder: HashingEmbedder())
        let hits = try await index.search("Як ви захищали плату від вологості?", fileIds: [fileId], limit: 1)
        #expect(hits.first?.tag == PageTag(fileId: fileId, pageNumber: 2))
    }

    @Test func switchedOffPagesAndOtherFilesAreNotFound() async throws {
        let (pipeline, database, _, _) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        guard case .added(let fileId) = try await pipeline.add(.pastedText(name: "a", text: "Метеостанція на STM32."), owner: .space(spaceId)) else { return }
        let index = SearchIndex(database: database, embedder: HashingEmbedder())
        #expect(try await index.search("STM32", fileIds: [fileId + 100], limit: 3).isEmpty)
        let pageId = try #require(try await MaterialRepository(database: database).pages(fileId: fileId).first?.id)
        try await MaterialRepository(database: database).setPage(pageId, enabled: false)
        #expect(try await index.search("STM32", fileIds: [fileId], limit: 3).isEmpty)
    }

    @Test func pagesFoundByBothIndexesRankFirst() {
        let scores = RankFusion.fuse([[1, 2, 3], [3, 4, 5]])
        #expect(scores.max { $0.value < $1.value }?.key == 3)
    }

    @Test func questionsBecomeStemmedTrigramQueries() {
        #expect(WordQuery.ftsExpression(for: "Чому метеостанція?") == "\"метеостанц\"")
        #expect(WordQuery.ftsExpression(for: "що це") == nil)
    }
}
