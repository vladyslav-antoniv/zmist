import Foundation
import GRDB

public enum AttachmentKind: String, Codable, Sendable {
    case screenshot
    case pastedImage = "pasted_image"
}

/// A screenshot or pasted image of a conversation.
public struct Attachment: Sendable, Hashable, Identifiable, TableRecord, SnakeCaseRecord {
    public static let databaseTableName = "attachments"

    public var id: Int64?
    public var conversationId: Int64
    public var kind: AttachmentKind
    /// Relative to the Zmist support folder.
    public var path: String
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var takenAt: Date
    /// The one answer this image went into (1.0 spec §4.7 «Screenshots»).
    public var usedByMessageId: Int64?

    public init(
        id: Int64? = nil,
        conversationId: Int64,
        kind: AttachmentKind,
        path: String,
        pixelWidth: Int,
        pixelHeight: Int,
        takenAt: Date = Date(),
        usedByMessageId: Int64? = nil
    ) {
        self.id = id
        self.conversationId = conversationId
        self.kind = kind
        self.path = path
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.takenAt = takenAt
        self.usedByMessageId = usedByMessageId
    }
}
