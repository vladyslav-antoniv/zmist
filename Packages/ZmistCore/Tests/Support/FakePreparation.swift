import Foundation
@testable import ZmistCore

/// Haiku's paid steps, answered locally and counted.
final class FakePreparation: PageDescriber, MapWriter, TokenCounter, @unchecked Sendable {
    private let lock = NSLock()
    private var descriptions = 0
    private var maps = 0
    private var counts = 0

    var describeCalls: Int { lock.withLock { descriptions } }
    var mapCalls: Int { lock.withLock { maps } }
    var countCalls: Int { lock.withLock { counts } }

    func describe(page: ExtractedPage, image: EncodedImage, isScan: Bool, fileId: Int64) async throws -> String {
        lock.withLock { descriptions += 1 }
        return isScan ? "Скан сторінки \(page.number): текст." : "Схема на сторінці \(page.number): блоки й стрілки."
    }

    func writeMap(fileName: String, pages: [Page], fileId: Int64) async throws -> FileMap {
        lock.withLock { maps += 1 }
        return FileMap(fileId: fileId, fileLine: "\(fileName), \(pages.count) pages",
                       sectionLines: "p. 1–\(pages.count) · усе", pageLines: pages.map { "p. \($0.number) · сторінка \($0.number)" }.joined(separator: "\n"))
    }

    /// Four characters a token: deterministic, so weights are predictable.
    func countTokens(_ request: ClaudeRequest) async throws -> Int {
        lock.withLock { counts += 1 }
        return request.allBlocks.reduce(0) { total, block in
            if case .text(let text, _, _) = block { return total + text.count / 4 }
            return total
        }
    }
}

struct Declining: PreparationApproval {
    func approve(fileName: String, estimatedCost: Money) async -> Bool { false }
}

enum PipelineHarness {
    static func make(approval: any PreparationApproval = AlwaysApprove()) throws -> (IngestionPipeline, AppDatabase, FakePreparation, MaterialFolders) {
        let database = try AppDatabase.inMemory()
        let folders = MaterialFolders(root: try FixtureFactory.folder())
        let fake = FakePreparation()
        let pipeline = IngestionPipeline(dependencies: .init(
            database: database, folders: folders, describer: fake, mapWriter: fake, counter: fake, embedder: HashingEmbedder(), approval: approval
        ))
        return (pipeline, database, fake, folders)
    }

    static func space(_ database: AppDatabase) async throws -> Int64 {
        try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book)).id!
    }
}
