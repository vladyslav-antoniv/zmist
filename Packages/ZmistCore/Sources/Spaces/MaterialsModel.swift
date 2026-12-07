import Foundation
import Observation

/// Screens 18–20 «Materials» and the materials part of screen 4: files of a
/// space or of a conversation, their modes, the «reads in full» meter.
@MainActor
@Observable
public final class MaterialsModel {
    public let owner: MaterialOwner
    public private(set) var files: [Material] = []
    public private(set) var problem: String?
    /// The reason a switch was refused, with the amount to free.
    public private(set) var refusal: FileModePlanner.SwitchCheck?
    public private(set) var working = false
    /// The list was read at least once; before that `files` is not "none".
    public private(set) var isLoaded = false

    private let pipeline: IngestionPipeline
    private let repository: MaterialRepository
    private let spaceId: Int64
    private var listener: Task<Void, Never>?

    public init(owner: MaterialOwner, spaceId: Int64, pipeline: IngestionPipeline, repository: MaterialRepository) {
        self.owner = owner
        self.spaceId = spaceId
        self.pipeline = pipeline
        self.repository = repository
        listener = Task { [weak self] in
            for await _ in await pipeline.updates() {
                // A screen that is gone must not keep its subscription.
                guard let self else { return }
                await self.reload()
            }
        }
    }

    /// Tokens of «reads in full» files against the 70,000 budget.
    public var readsInFullUsed: Int {
        files.filter { $0.mode == .readsInFull && $0.status == .ready }.reduce(0) { $0 + ($1.weightTokens ?? 0) }
    }

    public func reload() async {
        do {
            files = try await repository.materials(of: owner)
            isLoaded = true
        } catch {
            problem = String(describing: error)
        }
    }

    public func add(_ sources: [MaterialSource]) async {
        working = true
        defer { working = false }
        for source in sources {
            do {
                if case .alreadyPresent = try await pipeline.add(source, owner: owner) {
                    problem = String(localized: "Already in this space")
                }
            } catch let error as IngestionError {
                problem = IngestionPipeline.describe(error)
            } catch {
                problem = String(describing: error)
            }
            await reload()
        }
    }

    public func delete(_ fileId: Int64) async {
        do {
            try await pipeline.delete(fileId: fileId)
        } catch {
            problem = String(describing: error)
        }
        await reload()
    }

    public func setMode(_ mode: FileMode, fileId: Int64) async {
        do {
            let check = try await repository.chooseMode(mode, fileId: fileId, spaceId: spaceId)
            refusal = check == .fits ? nil : check
        } catch {
            problem = String(describing: error)
        }
        await reload()
    }

    public func dismissProblem() {
        problem = nil
        refusal = nil
    }
}

/// What one question costs with these materials (screen 20): the quick
/// answer reads the cache, the detailed one pays full price for its pages.
public enum QuestionPriceEstimate {
    public static func quick(readsInFull: Int) -> Money {
        Pricing.price(of: TokenUsage(inputTokens: Budgets.estimateConversationTokens, cacheReadTokens: readsInFull,
                                     outputTokens: Budgets.quickAnswerMaxTokens / 2), model: .haiku)
    }

    public static func detailed(_ model: DetailedModel) -> Money {
        Pricing.price(of: TokenUsage(inputTokens: Budgets.detailedPagesTokenCeiling + Budgets.estimateConversationTokens,
                                     outputTokens: Budgets.detailedAnswerMaxTokens(for: model.claudeModel)), model: model.claudeModel)
    }
}

/// Finds files and pages behind source chips (screens 24, 25).
public struct SourceDirectory: Sendable {
    private let repository: MaterialRepository
    private let folders: MaterialFolders

    public init(database: AppDatabase, folders: MaterialFolders) {
        self.repository = MaterialRepository(database: database)
        self.folders = folders
    }

    public struct SourcePage: Sendable {
        public let fileName: String
        public let page: Page
        public let imageURL: URL?
        public let originalURL: URL?
    }

    public func page(_ tag: PageTag) async throws -> SourcePage? {
        guard let page = try await repository.pages(fileId: tag.fileId).first(where: { $0.number == tag.pageNumber }) else { return nil }
        let file = try await repository.database.writer.read { db in try Material.fetchOne(db, key: tag.fileId) }
        return SourcePage(fileName: file?.name ?? "", page: page, imageURL: page.imagePath.map(folders.url),
                          originalURL: file.flatMap { $0.storedPath.isEmpty ? nil : folders.url($0.storedPath) })
    }

    public func imageURL(_ relativePath: String) -> URL { folders.url(relativePath) }

    public func fileNames() async throws -> [Int64: String] {
        try await repository.database.writer.read { db in
            Dictionary(uniqueKeysWithValues: try Material.fetchAll(db).compactMap { file in file.id.map { ($0, file.name) } })
        }
    }
}
