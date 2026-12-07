import Foundation
import GRDB

/// One conversation as screen 14 «History» lists it.
public struct HistoryRow: Sendable, Hashable, Identifiable {
    public let conversation: Conversation
    public let utteranceCount: Int
    public let answerCount: Int
    /// `nil` while the conversation has not ended.
    public let duration: Duration?
    /// Every request logged for it, transcription included.
    public let cost: Money
    public var id: Int64? { conversation.id }
}

/// Removes one material with everything made from it.
public protocol MaterialDeleting: Sendable {
    func delete(fileId: Int64) async throws
}

extension IngestionPipeline: MaterialDeleting {}

/// Screen 14: a space's conversations, search, delete.
public struct ConversationHistory: Sendable {
    private let database: AppDatabase
    private let folders: MaterialFolders
    private let materials: any MaterialDeleting

    public init(database: AppDatabase, folders: MaterialFolders, materials: any MaterialDeleting) {
        self.database = database
        self.folders = folders
        self.materials = materials
    }

    /// Newest first. A query keeps the conversations where every word of it
    /// appears in the topic or in any message, in any case form.
    public func rows(spaceId: Int64, matching query: String = "") async throws -> [HistoryRow] {
        let words = Self.searchWords(query)
        return try await database.writer.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT conversations.*,
                       (SELECT count(*) FROM messages WHERE conversation_id = conversations.id AND kind = 'utterance') AS utterance_count,
                       (SELECT count(*) FROM messages WHERE conversation_id = conversations.id
                                                        AND kind IN ('quick_answer', 'detailed_answer')) AS answer_count,
                       (SELECT COALESCE(SUM(price_nanodollars), 0) FROM usage_log WHERE conversation_id = conversations.id) AS cost
                FROM conversations WHERE space_id = ? ORDER BY started_at DESC
                """, arguments: [spaceId])
            let matching = words.isEmpty ? nil : try Self.conversationsContaining(words, spaceId: spaceId, db)
            return try rows.compactMap { row in
                let conversation = try Conversation(row: row)
                if let matching, let id = conversation.id, !matching.contains(id) { return nil }
                return HistoryRow(
                    conversation: conversation, utteranceCount: row["utterance_count"], answerCount: row["answer_count"],
                    duration: conversation.endedAt.map { .seconds(max(0, $0.timeIntervalSince(conversation.startedAt))) },
                    cost: Money(nanodollars: row["cost"])
                )
            }
        }
    }

    /// Deletes the conversation, its own files and its screenshots, from the
    /// database and from disk. Its `usage_log` rows stay: today's spending
    /// must not drop below the daily limit because a conversation was deleted.
    public func delete(conversationId: Int64) async throws {
        let (fileIds, shots) = try await database.writer.read { db in
            (try Int64.fetchAll(db, sql: "SELECT id FROM files WHERE conversation_id = ?", arguments: [conversationId]),
             try String.fetchAll(db, sql: "SELECT path FROM attachments WHERE conversation_id = ?", arguments: [conversationId]))
        }
        for fileId in fileIds { try await materials.delete(fileId: fileId) }
        _ = try await database.writer.write { db in try Conversation.deleteOne(db, key: conversationId) }
        for shot in shots { try folders.remove(shot) }
    }

    static func searchWords(_ query: String) -> [String] {
        let words = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.compactMap { WordQuery.stem($0) }
    }

    private static func conversationsContaining(_ words: [String], spaceId: Int64, _ db: Database) throws -> Set<Int64> {
        var found: [Int64: Set<String>] = [:]
        func scan(_ conversationId: Int64, _ text: String) {
            let lowered = text.lowercased()
            for word in words where lowered.contains(word) { found[conversationId, default: []].insert(word) }
        }
        for row in try Row.fetchAll(db, sql: "SELECT id, topic FROM conversations WHERE space_id = ?", arguments: [spaceId]) {
            scan(row["id"], row["topic"])
        }
        let messages = try Row.fetchCursor(db, sql: """
            SELECT messages.conversation_id, messages.text FROM messages
            JOIN conversations ON conversations.id = messages.conversation_id WHERE conversations.space_id = ?
            """, arguments: [spaceId])
        while let row = try messages.next() { scan(row["conversation_id"], row["text"]) }
        return Set(found.filter { $0.value.count == Set(words).count }.keys)
    }
}
