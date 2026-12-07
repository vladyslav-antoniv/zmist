import CryptoKit
import Foundation
import GRDB

/// Asked before a file's paid preparation costs more than $0.10 (§3.3).
public protocol PreparationApproval: Sendable {
    func approve(fileName: String, estimatedCost: Money) async -> Bool
}

public struct AlwaysApprove: PreparationApproval {
    public init() {}
    public func approve(fileName: String, estimatedCost: Money) async -> Bool { true }
}

public struct IngestionProgress: Sendable, Equatable {
    public let fileId: Int64
    public let step: IngestionStep
}

/// The nine steps of 1.0 spec §3.3, one file at a time, resumable: each
/// finished step is recorded in `files.completed_step`, and every step can
/// run again over its own output without paying twice.
public actor IngestionPipeline {
    public struct Dependencies: Sendable {
        public let database: AppDatabase
        public let folders: MaterialFolders
        public let describer: any PageDescriber
        public let mapWriter: any MapWriter
        public let counter: any TokenCounter
        public let embedder: any Embedder
        public let approval: any PreparationApproval

        public init(database: AppDatabase, folders: MaterialFolders, describer: any PageDescriber, mapWriter: any MapWriter,
                    counter: any TokenCounter, embedder: any Embedder, approval: any PreparationApproval = AlwaysApprove()) {
            self.database = database
            self.folders = folders
            self.describer = describer
            self.mapWriter = mapWriter
            self.counter = counter
            self.embedder = embedder
            self.approval = approval
        }
    }

    let dependencies: Dependencies
    private var subscribers: [UUID: AsyncStream<IngestionProgress>.Continuation] = [:]

    public init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    /// Every finished step and the end of processing, for each screen that listens.
    public func updates() -> AsyncStream<IngestionProgress> {
        let (stream, continuation) = AsyncStream<IngestionProgress>.makeStream()
        let id = UUID()
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in Task { await self?.unsubscribe(id) } }
        return stream
    }

    private func unsubscribe(_ id: UUID) { subscribers[id] = nil }

    private func publish(_ progress: IngestionProgress) {
        subscribers.values.forEach { $0.yield(progress) }
    }

    /// Steps 1–2, then the rest. The same bytes twice in one owner process nothing.
    public func add(_ source: MaterialSource, owner: MaterialOwner) async throws -> AddOutcome {
        let (data, name, format) = try Self.read(source)
        guard data.count <= Budgets.fileMaxBytes else { throw IngestionError.tooLarge(bytes: Int64(data.count)) }
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let database = dependencies.database
        if let existing = try await database.writer.read({ db in
            try MaterialRepository.request(owner).filter(Column("sha256") == sha).fetchOne(db)
        }), let id = existing.id {
            return .alreadyPresent(fileId: id)
        }
        if case .space = owner {
            let count = try await database.writer.read { db in try MaterialRepository.request(owner).fetchCount(db) }
            guard count < Budgets.spaceMaxFiles else { throw IngestionError.spaceFull }
        }
        var storedPath = ""
        if case .file(let url) = source {
            storedPath = dependencies.folders.copyPath(sha256: sha, extension: url.pathExtension.lowercased())
            try dependencies.folders.write(data, to: storedPath)
        }
        let row = Material(owner: owner, name: name, format: format, sha256: sha, byteCount: Int64(data.count),
                           storedPath: storedPath, completedStep: IngestionStep.registered.rawValue)
        let fileId = try await database.writer.write { db -> Int64 in
            var inserted = row
            try inserted.insert(db)
            return inserted.id ?? 0
        }
        if case .pastedText(_, let text) = source { try await storePastedText(text, fileId: fileId) }
        await process(fileId: fileId)
        return .added(fileId: fileId)
    }

    /// After a restart: every file still `processing` continues from its last step.
    public func resumeUnfinished() async throws {
        let ids = try await dependencies.database.writer.read { db in
            try Int64.fetchAll(db, sql: "SELECT id FROM files WHERE status = 'processing' ORDER BY id")
        }
        for id in ids { await process(fileId: id) }
    }

    /// Removes everything of §3.2: the copy, page images, pages, map, chunks, vectors.
    public func delete(fileId: Int64) async throws {
        let (file, images) = try await dependencies.database.writer.read { db in
            (try Material.fetchOne(db, key: fileId),
             try String.fetchAll(db, sql: "SELECT image_path FROM pages WHERE file_id = ? AND image_path IS NOT NULL", arguments: [fileId]))
        }
        guard let file else { return }
        let copyIsShared = try await dependencies.database.writer.write { db in
            _ = try Material.deleteOne(db, key: fileId)
            return try Material.filter(Column("stored_path") == file.storedPath).fetchCount(db) > 0
        }
        // The copy is named by its hash, so the same file in another space or conversation shares it.
        if !file.storedPath.isEmpty, !copyIsShared { try dependencies.folders.remove(file.storedPath) }
        for image in images { try dependencies.folders.remove(image) }
        if let spaceId = file.spaceId { try await MaterialRepository(database: dependencies.database).replanModes(spaceId: spaceId) }
    }

    func process(fileId: Int64) async {
        do {
            for step in IngestionStep.allCases where step > IngestionStep.registered {
                guard let file = try await loadFile(fileId), file.status == .processing else { return }
                guard file.completedStep < step.rawValue else { continue }
                try await run(step, file: file)
                try await dependencies.database.writer.write { db in
                    try db.execute(sql: "UPDATE files SET completed_step = ? WHERE id = ?", arguments: [step.rawValue, fileId])
                }
                publish(IngestionProgress(fileId: fileId, step: step))
            }
            try await finish(fileId)
        } catch {
            try? await dependencies.database.writer.write { db in
                try db.execute(sql: "UPDATE files SET status = 'failed', failure = ? WHERE id = ?", arguments: [Self.describe(error), fileId])
            }
        }
        // The status changed after the last step was published: without this
        // a screen keeps showing "Preparing" for a file that is ready or failed.
        publish(IngestionProgress(fileId: fileId, step: .embedded))
    }

    private func finish(_ fileId: Int64) async throws {
        let file = try await dependencies.database.writer.write { db -> Material? in
            try db.execute(sql: "UPDATE files SET status = 'ready', failure = NULL WHERE id = ?", arguments: [fileId])
            return try Material.fetchOne(db, key: fileId)
        }
        guard let file else { return }
        let repository = MaterialRepository(database: dependencies.database)
        if let spaceId = file.spaceId { try await repository.replanModes(spaceId: spaceId) }
        if let conversationId = file.conversationId {
            let spaceId = try await dependencies.database.writer.read { db in
                try Int64.fetchOne(db, sql: "SELECT space_id FROM conversations WHERE id = ?", arguments: [conversationId])
            }
            if let spaceId { try await repository.replanModes(spaceId: spaceId, conversationId: conversationId) }
        }
    }

    func loadFile(_ fileId: Int64) async throws -> Material? {
        try await dependencies.database.writer.read { db in try Material.fetchOne(db, key: fileId) }
    }

    private static func read(_ source: MaterialSource) throws -> (Data, String, MaterialFormat) {
        switch source {
        case .pastedText(let name, let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw IngestionError.empty }
            return (Data(text.utf8), name, .pastedText)
        case .file(let url):
            let format = try FormatRegistry.format(of: url)
            do {
                return (try Data(contentsOf: url), url.lastPathComponent, format)
            } catch {
                throw IngestionError.unreadable(error.localizedDescription)
            }
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case IngestionError.passwordProtected: "The PDF is password-protected. Remove the password and add it again."
        case IngestionError.unsupportedFormat(let advice): advice
        case IngestionError.unreadable(let reason): "The file could not be read: \(reason)"
        case IngestionError.empty: "The file has no text or pictures."
        default: String(describing: error)
        }
    }
}
