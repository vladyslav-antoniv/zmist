import Foundation

/// What the chat shows for a channel while someone is speaking.
public struct LiveUtterance: Sendable, Equatable {
    public let speaker: Speaker
    public let text: String
    public let startedAt: Date

    public init(speaker: Speaker, text: String, startedAt: Date) {
        self.speaker = speaker
        self.text = text
        self.startedAt = startedAt
    }
}

/// Writes utterances the moment they are final (CLAUDE.md «Core guardrails»).
public protocol UtteranceStore: Sendable {
    /// Inserts a new utterance row; returns its id.
    func insertUtterance(_ message: StoredMessage) async throws -> Int64
    /// Replaces the text and end of a row when a neighbor is merged into it.
    func extendUtterance(id: Int64, text: String, endedAt: Date) async throws
}

/// Writes the rolling summary (1.0 spec §4.6). Haiku in the app.
public protocol SummaryWriter: Sendable {
    func writeSummary(previous: String, utterances: [StoredMessage]) async throws -> String
}
