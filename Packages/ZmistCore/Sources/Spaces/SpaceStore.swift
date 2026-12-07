import Foundation
import GRDB

/// A space as the spaces list shows it (screen 3).
public struct SpaceSummary: Sendable, Hashable, Identifiable {
    public let space: Space
    public let fileCount: Int
    public let conversationCount: Int

    public var id: Int64? { space.id }

    public init(space: Space, fileCount: Int, conversationCount: Int) {
        self.space = space
        self.fileCount = fileCount
        self.conversationCount = conversationCount
    }
}

public enum SpaceValidationError: Error, Equatable, Sendable {
    case emptyName
    case textTooLong(field: String, limit: Int)
}

public protocol SpaceStore: Sendable {
    func spaceSummaries() async throws -> [SpaceSummary]
    func space(id: Int64) async throws -> Space?
    /// Validates and inserts; returns the space with its id.
    func insertSpace(_ space: Space) async throws -> Space
    func updateSpace(_ space: Space) async throws
    /// Deletes the space and, by cascade, its conversations and files.
    func deleteSpace(id: Int64) async throws
}

public struct DatabaseSpaceStore: SpaceStore {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func spaceSummaries() async throws -> [SpaceSummary] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT spaces.*,
                       (SELECT count(*) FROM files WHERE files.space_id = spaces.id) AS file_count,
                       (SELECT count(*) FROM conversations WHERE conversations.space_id = spaces.id) AS conversation_count
                FROM spaces
                ORDER BY spaces.created_at, spaces.id
                """)
            return try rows.map { row in
                SpaceSummary(space: try Space(row: row), fileCount: row["file_count"], conversationCount: row["conversation_count"])
            }
        }
    }

    public func space(id: Int64) async throws -> Space? {
        try await database.writer.read { db in try Space.fetchOne(db, key: id) }
    }

    public func insertSpace(_ space: Space) async throws -> Space {
        try SpaceRules.validate(space)
        return try await database.writer.write { db in
            var inserted = space
            try inserted.insert(db)
            return inserted
        }
    }

    public func updateSpace(_ space: Space) async throws {
        try SpaceRules.validate(space)
        try await database.writer.write { db in try space.update(db) }
    }

    public func deleteSpace(id: Int64) async throws {
        _ = try await database.writer.write { db in try Space.deleteOne(db, key: id) }
    }
}

/// Limits of 1.0 spec §1.3 «Spaces».
public enum SpaceRules {
    public static func validate(_ space: Space) throws {
        guard !space.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SpaceValidationError.emptyName
        }
        if space.description.count > Budgets.spaceTextMaxCharacters {
            throw SpaceValidationError.textTooLong(field: "description", limit: Budgets.spaceTextMaxCharacters)
        }
        if space.aboutMe.count > Budgets.spaceTextMaxCharacters {
            throw SpaceValidationError.textTooLong(field: "aboutMe", limit: Budgets.spaceTextMaxCharacters)
        }
        if space.otherSideName.count > Budgets.otherSideNameMaxCharacters {
            throw SpaceValidationError.textTooLong(field: "otherSideName", limit: Budgets.otherSideNameMaxCharacters)
        }
    }
}
