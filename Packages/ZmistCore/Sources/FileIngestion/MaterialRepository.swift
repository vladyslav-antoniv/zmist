import Foundation
import GRDB

/// Reads and writes materials, their pages and modes.
public struct MaterialRepository: Sendable {
    let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func materials(of owner: MaterialOwner) async throws -> [Material] {
        try await database.writer.read { db in try Self.request(owner).order(Column("added_at"), Column("id")).fetchAll(db) }
    }

    public func pages(fileId: Int64) async throws -> [Page] {
        try await database.writer.read { db in
            try Page.filter(Column("file_id") == fileId).order(Column("number")).fetchAll(db)
        }
    }

    public func map(fileId: Int64) async throws -> FileMap? {
        try await database.writer.read { db in try FileMap.fetchOne(db, key: fileId) }
    }

    static func request(_ owner: MaterialOwner) -> QueryInterfaceRequest<Material> {
        switch owner {
        case .space(let id): Material.filter(Column("space_id") == id)
        case .conversation(let id): Material.filter(Column("conversation_id") == id)
        }
    }

    /// Re-plans the modes of a space's files, then of a conversation's files
    /// against what the space left (1.0 spec §3.9).
    public func replanModes(spaceId: Int64, conversationId: Int64? = nil) async throws {
        try await database.writer.write { db in
            let spaceFiles = try Self.request(.space(spaceId)).order(Column("added_at"), Column("id")).fetchAll(db)
            let spaceModes = FileModePlanner.plan(spaceFiles.map(Self.candidate), budget: Budgets.readsInFullTokens)
            try Self.apply(spaceModes, to: spaceFiles, db)
            guard let conversationId else { return }
            let used = spaceFiles.filter { spaceModes[$0.id ?? 0] == .readsInFull }.reduce(0) { $0 + ($1.weightTokens ?? 0) }
            let files = try Self.request(.conversation(conversationId)).order(Column("added_at"), Column("id")).fetchAll(db)
            try Self.apply(FileModePlanner.plan(files.map(Self.candidate), budget: Budgets.readsInFullTokens - used), to: files, db)
        }
    }

    /// After the call, a conversation's file joins its space (1.0 spec §3.9).
    /// The same file already in the space is not added twice.
    public func moveToSpace(fileId: Int64) async throws -> MoveToSpaceOutcome {
        let outcome: (MoveToSpaceOutcome, Int64) = try await database.writer.write { db in
            guard let file = try Material.fetchOne(db, key: fileId), let conversationId = file.conversationId,
                  let conversation = try Conversation.fetchOne(db, key: conversationId) else {
                throw MaterialMoveError.notAConversationFile(fileId)
            }
            let spaceId = conversation.spaceId
            let duplicate = try Material.filter(Column("space_id") == spaceId && Column("sha256") == file.sha256).fetchCount(db) > 0
            guard !duplicate else { return (.alreadyInSpace, spaceId) }
            try db.execute(sql: "UPDATE files SET space_id = ?, conversation_id = NULL WHERE id = ?", arguments: [spaceId, fileId])
            return (.moved, spaceId)
        }
        if outcome.0 == .moved { try await replanModes(spaceId: outcome.1) }
        return outcome.0
    }

    /// The user's switch; a switch to «reads in full» that does not fit is refused.
    public func chooseMode(_ mode: FileMode, fileId: Int64, spaceId: Int64) async throws -> FileModePlanner.SwitchCheck {
        let check: FileModePlanner.SwitchCheck = try await database.writer.read { db in
            guard mode == .readsInFull else { return .fits }
            let files = try Self.request(.space(spaceId)).order(Column("added_at"), Column("id")).fetchAll(db)
            return FileModePlanner.checkSwitchToFull(fileId, candidates: files.map(Self.candidate), budget: Budgets.readsInFullTokens)
        }
        guard check == .fits else { return check }
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE files SET mode = ?, mode_chosen_by_user = 1 WHERE id = ?", arguments: [mode.rawValue, fileId])
        }
        try await replanModes(spaceId: spaceId)
        return .fits
    }

    /// Switching a page off removes it from reading, search and the budget.
    public func setPage(_ pageId: Int64, enabled: Bool) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE pages SET enabled = ? WHERE id = ?", arguments: [enabled, pageId])
            try db.execute(sql: """
                UPDATE files SET weight_tokens = (SELECT SUM(weight_tokens) FROM pages WHERE pages.file_id = files.id AND enabled = 1)
                WHERE id = (SELECT file_id FROM pages WHERE id = ?) AND weight_tokens IS NOT NULL
                """, arguments: [pageId])
        }
    }

    private static func candidate(_ file: Material) -> FileModePlanner.Candidate {
        FileModePlanner.Candidate(
            fileId: file.id ?? 0, weight: file.status == .ready ? file.weightTokens : nil,
            userChoice: file.modeChosenByUser ? file.mode : nil
        )
    }

    private static func apply(_ modes: [Int64: FileMode], to files: [Material], _ db: Database) throws {
        for file in files {
            guard let id = file.id, let mode = modes[id], mode != file.mode else { continue }
            try db.execute(sql: "UPDATE files SET mode = ? WHERE id = ?", arguments: [mode.rawValue, id])
        }
    }
}

public enum MoveToSpaceOutcome: Sendable, Equatable {
    case moved
    case alreadyInSpace
}

public enum MaterialMoveError: Error, Equatable, Sendable {
    case notAConversationFile(Int64)
}
