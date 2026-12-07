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
    /// Recorded in «Record only» (screen 14 says so).
    public var recordOnly: Bool
    /// Written only on ⌃⌥E or the button on screen 13; `nil` until then.
    public var afterCallSummary: String?

    public init(
        id: Int64? = nil,
        spaceId: Int64,
        topic: String = "",
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        rollingSummary: String = "",
        summaryCoversUntil: Date? = nil,
        recordOnly: Bool = false,
        afterCallSummary: String? = nil
    ) {
        self.id = id
        self.spaceId = spaceId
        self.topic = topic
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.rollingSummary = rollingSummary
        self.summaryCoversUntil = summaryCoversUntil
        self.recordOnly = recordOnly
        self.afterCallSummary = afterCallSummary
    }
}
