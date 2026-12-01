import Foundation
import GRDB

/// One recorded or typed session inside a space.
public struct Conversation: Sendable, Hashable, Identifiable, TableRecord, SnakeCaseRecord {
    public static let databaseTableName = "conversations"

    public var id: Int64?
    public var spaceId: Int64
    public var topic: String
    public var startedAt: Date
    /// `nil` while recording, and after a crash until restored.
    public var endedAt: Date?
    public var rollingSummary: String
    /// The last utterance time the rolling summary covers.
    public var summaryCoversUntil: Date?

    public init(
        id: Int64? = nil,
        spaceId: Int64,
        topic: String = "",
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        rollingSummary: String = "",
        summaryCoversUntil: Date? = nil
    ) {
        self.id = id
        self.spaceId = spaceId
        self.topic = topic
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.rollingSummary = rollingSummary
        self.summaryCoversUntil = summaryCoversUntil
    }
}
