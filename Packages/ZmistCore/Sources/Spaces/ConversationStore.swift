import Foundation
import GRDB

/// A past conversation as the list under "New conversation" shows it.
public struct ConversationSummary: Sendable, Hashable, Identifiable {
    public let conversation: Conversation
    public let utteranceCount: Int
    public var id: Int64? { conversation.id }
}

public protocol ConversationStore: Sendable {
    func startConversation(spaceId: Int64, topic: String, at start: Date, recordOnly: Bool) async throws -> Conversation
    func endConversation(id: Int64, at end: Date) async throws
    func pastConversations(spaceId: Int64) async throws -> [ConversationSummary]
    func messages(conversationId: Int64) async throws -> [StoredMessage]
    /// Inserts a typed question or an answer; returns its id.
    func insertMessage(_ message: StoredMessage) async throws -> Int64
    /// Throws `ConversationStoreError.notFound` when the row is gone.
    func conversation(id: Int64) async throws -> Conversation
    func insertAttachment(_ attachment: Attachment) async throws -> Int64
    /// The one answer a screenshot went into (1.0 spec §4.7).
    func markAttachment(_ id: Int64, usedBy messageId: Int64) async throws
}

public enum ConversationStoreError: Error, Equatable, Sendable {
    case notFound(Int64)
}

public struct DatabaseConversationStore: ConversationStore {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func startConversation(spaceId: Int64, topic: String, at start: Date, recordOnly: Bool) async throws -> Conversation {
        try await database.writer.write { db in
            var conversation = Conversation(spaceId: spaceId, topic: topic, startedAt: start, recordOnly: recordOnly)
            try conversation.insert(db)
            return conversation
        }
    }

    public func endConversation(id: Int64, at end: Date) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE conversations SET ended_at = ? WHERE id = ?", arguments: [end, id])
        }
    }

    public func pastConversations(spaceId: Int64) async throws -> [ConversationSummary] {
        try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT conversations.*,
                       (SELECT count(*) FROM messages WHERE messages.conversation_id = conversations.id AND kind = 'utterance') AS utterance_count
                FROM conversations WHERE space_id = ? ORDER BY started_at DESC
                """, arguments: [spaceId])
            return try rows.map { ConversationSummary(conversation: try Conversation(row: $0), utteranceCount: $0["utterance_count"]) }
        }
    }

    public func insertMessage(_ message: StoredMessage) async throws -> Int64 {
        try await database.writer.write { db in
            var row = message
            try row.insert(db)
            guard let id = row.id else { throw ConversationStoreError.notFound(-1) }
            return id
        }
    }

    public func insertAttachment(_ attachment: Attachment) async throws -> Int64 {
        try await database.writer.write { db in
            var row = attachment
            try row.insert(db)
            guard let id = row.id else { throw ConversationStoreError.notFound(-1) }
            return id
        }
    }

    public func markAttachment(_ id: Int64, usedBy messageId: Int64) async throws {
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE attachments SET used_by_message_id = ? WHERE id = ?", arguments: [messageId, id])
        }
    }

    public func conversation(id: Int64) async throws -> Conversation {
        guard let found = try await database.writer.read({ db in try Conversation.fetchOne(db, key: id) }) else {
            throw ConversationStoreError.notFound(id)
        }
        return found
    }

    public func messages(conversationId: Int64) async throws -> [StoredMessage] {
        try await database.writer.read { db in
            try StoredMessage.filter(Column("conversation_id") == conversationId).order(Column("started_at"), Column("id")).fetchAll(db)
        }
    }
}
