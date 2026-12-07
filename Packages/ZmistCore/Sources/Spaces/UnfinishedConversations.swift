import Foundation
import GRDB

/// After a crash, conversations that were never closed (1.0 spec §6.3
/// «Crash»). Their utterances are already in the database.
public struct UnfinishedConversations: Sendable {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    /// Unclosed conversations other than the one recording now: a crash left them.
    public func list(excluding recording: Int64? = nil) async throws -> [Conversation] {
        try await database.writer.read { db in
            try Conversation.filter(Column("ended_at") == nil).order(Column("started_at").desc).fetchAll(db)
                .filter { $0.id != recording }
        }
    }

    /// Ends it at its last message, or at its start if nothing was said.
    public func close(_ conversationId: Int64) async throws {
        try await database.writer.write { db in
            try db.execute(sql: """
                UPDATE conversations SET ended_at = COALESCE(
                    (SELECT MAX(ended_at) FROM messages WHERE conversation_id = conversations.id), started_at)
                WHERE id = ? AND ended_at IS NULL
                """, arguments: [conversationId])
        }
    }
}
