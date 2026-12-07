import Foundation
import GRDB

/// JSON export in the two formats of docs/contracts/json-export.md.
public struct ConversationExport: Sendable {
    public static let version = 1
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func json(conversationId: Int64, format: JSONExportFormat) async throws -> Data {
        let record = try await read(conversationId)
        let value = format == .simple ? Self.simple(record) : Self.full(record)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    struct Record {
        var conversation: Conversation
        var space: Space
        var messages: [StoredMessage]
        var files: [(file: Material, pages: Int)]
        var attachments: [Attachment]
        var usage: [UsageEntry]
        /// Names of every file a source tag may point at, this conversation's or the space's.
        var fileNames: [Int64: String]
    }

    private func read(_ conversationId: Int64) async throws -> Record {
        try await database.writer.read { db in
            guard let conversation = try Conversation.fetchOne(db, key: conversationId) else {
                throw ConversationStoreError.notFound(conversationId)
            }
            guard let space = try Space.fetchOne(db, key: conversation.spaceId) else { throw ConversationStoreError.notFound(conversationId) }
            let files = try Material.filter(Column("conversation_id") == conversationId).order(Column("id")).fetchAll(db)
            let pages = try Dictionary(uniqueKeysWithValues: Row.fetchAll(db, sql: """
                SELECT file_id, count(*) AS pages FROM pages WHERE file_id IN (SELECT id FROM files WHERE conversation_id = ?) GROUP BY file_id
                """, arguments: [conversationId]).map { ($0["file_id"] as Int64, $0["pages"] as Int) })
            let names = try Dictionary(uniqueKeysWithValues: Row.fetchAll(db, sql: """
                SELECT id, name FROM files WHERE conversation_id = ? OR space_id = ?
                """, arguments: [conversationId, conversation.spaceId]).map { ($0["id"] as Int64, $0["name"] as String) })
            return Record(
                conversation: conversation, space: space,
                messages: try StoredMessage.filter(Column("conversation_id") == conversationId).order(Column("started_at"), Column("id")).fetchAll(db),
                files: files.map { ($0, pages[$0.id ?? -1] ?? 0) },
                attachments: try Attachment.filter(Column("conversation_id") == conversationId).order(Column("id")).fetchAll(db),
                usage: try UsageEntry.filter(Column("conversation_id") == conversationId).order(Column("started_at"), Column("id")).fetchAll(db),
                fileNames: names
            )
        }
    }

    static func simple(_ record: Record) -> JSONValue {
        .object(header(record, format: "zmist.conversation.simple") + [
            ("messages", .array(record.messages.map { message in
                .object([
                    ("at", date(message.startedAt)),
                    ("who", .string(MessageLabel.who(message))),
                    ("label", .string(MessageLabel.text(for: message, otherSideLabel: record.space.otherSideLabel))),
                    ("text", .string(message.text)),
                ])
            })),
        ])
    }

    static func full(_ record: Record) -> JSONValue {
        let cost = record.usage.reduce(Int64(0)) { $0 + $1.priceNanodollars }
        return .object(header(record, format: "zmist.conversation.full") + [
            ("conversationId", integer(record.conversation.id)),
            ("recordOnly", .bool(record.conversation.recordOnly)),
            ("summary", record.conversation.afterCallSummary.map(JSONValue.string) ?? .null),
            ("costNanodollars", .number(Double(cost))),
            ("messages", .array(record.messages.map { message in
                .object([
                    ("id", integer(message.id)),
                    ("at", date(message.startedAt)),
                    ("endedAt", date(message.endedAt)),
                    ("who", .string(MessageLabel.who(message))),
                    ("kind", .string(message.kind.rawValue)),
                    ("label", .string(MessageLabel.text(for: message, otherSideLabel: record.space.otherSideLabel))),
                    ("text", .string(message.text)),
                    ("model", message.model.map { .string($0.rawValue) } ?? .null),
                    ("sources", message.sources.map { tags in
                        .array(tags.map { tag in
                            .object([("file", record.fileNames[tag.fileId].map(JSONValue.string) ?? .null), ("page", .number(Double(tag.pageNumber)))])
                        })
                    } ?? .null),
                    ("questionId", integer(message.questionMessageId)),
                ])
            })),
            ("files", .array(record.files.map { entry in
                .object([
                    ("name", .string(entry.file.name)),
                    ("format", .string(entry.file.format.rawValue)),
                    ("pages", .number(Double(entry.pages))),
                    ("mode", .string(entry.file.mode.rawValue)),
                ])
            })),
            ("attachments", .array(record.attachments.map { attachment in
                .object([
                    ("kind", .string(attachment.kind.rawValue)),
                    ("at", date(attachment.takenAt)),
                    ("usedByMessageId", integer(attachment.usedByMessageId)),
                ])
            })),
            ("usage", .array(record.usage.map { entry in
                .object([
                    ("step", .string(entry.step.rawValue)),
                    ("model", .string(entry.model)),
                    ("at", date(entry.startedAt)),
                    ("inputTokens", .number(Double(entry.inputTokens))),
                    ("cacheReadTokens", .number(Double(entry.cacheReadTokens))),
                    ("cacheWriteTokens", .number(Double(entry.cacheWriteFiveMinuteTokens + entry.cacheWriteOneHourTokens))),
                    ("outputTokens", .number(Double(entry.outputTokens))),
                    ("audioMilliseconds", .number(Double(entry.audioMilliseconds))),
                    ("priceNanodollars", .number(Double(entry.priceNanodollars))),
                ])
            })),
        ])
    }

    private static func header(_ record: Record, format: String) -> [(String, JSONValue)] {
        [
            ("format", .string(format)),
            ("version", .number(Double(version))),
            ("space", .string(record.space.name)),
            ("topic", .string(record.conversation.topic)),
            ("startedAt", date(record.conversation.startedAt)),
            ("endedAt", record.conversation.endedAt.map(date) ?? .null),
        ]
    }

    private static func integer(_ value: Int64?) -> JSONValue {
        value.map { .number(Double($0)) } ?? .null
    }

    private static func date(_ value: Date) -> JSONValue {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return .string(formatter.string(from: value))
    }
}
