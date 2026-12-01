import Foundation

/// The part of the conversation an answer sees (1.0 spec §4.6): the rolling
/// summary, then every utterance it does not cover, at least the window.
public struct ConversationWindow: Sendable, Equatable {
    public let summary: String
    public let utterances: [StoredMessage]

    public static func select(
        conversation: Conversation, messages: [StoredMessage], window: Duration, now: Date
    ) -> ConversationWindow {
        let windowStart = now.addingTimeInterval(-window.seconds)
        let covered = conversation.summaryCoversUntil ?? conversation.startedAt
        // Never further back than one summary interval before the window: a
        // summary that failed or was skipped must not pull in the whole call.
        let floor = windowStart.addingTimeInterval(-Budgets.rollingSummaryInterval.seconds)
        let start = max(min(covered, windowStart), floor)
        let spoken = messages.filter { ($0.kind == .utterance || $0.kind == .typedQuestion) && $0.endedAt > start }
        return ConversationWindow(summary: conversation.rollingSummary, utterances: spoken)
    }

    /// The last thing the other side said, the default question.
    public static func lastQuestion(in messages: [StoredMessage]) -> StoredMessage? {
        messages.last { $0.kind == .utterance && $0.speaker == .them }
    }

    /// `[12:03] Them: …` — one line per utterance, times from the call start.
    public func transcript(since start: Date) -> String {
        utterances.map { message in
            let offset = Int(max(0, message.startedAt.timeIntervalSince(start)))
            let who: String
            switch (message.kind, message.speaker) {
            case (.typedQuestion, _): who = "Typed question"
            case (_, .me?): who = "Me"
            default: who = "Them"
            }
            return String(format: "[%02d:%02d] ", offset / 60, offset % 60) + who + ": " + message.text
        }.joined(separator: "\n")
    }
}
