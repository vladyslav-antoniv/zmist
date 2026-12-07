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

    /// The line a hotkey answers, among the lines of the last
    /// `questionLookBack`: the other side's last line of real length; else
    /// the last line of real length by either side; else the other side's
    /// last line; else the last line.
    public static func lastQuestion(in messages: [StoredMessage]) -> StoredMessage? {
        let spoken = messages.filter { $0.kind == .utterance }
        guard let newest = spoken.last else { return nil }
        let earliest = newest.startedAt.addingTimeInterval(-Budgets.questionLookBack.seconds)
        let recent = spoken.filter { $0.startedAt >= earliest }
        let theirs = recent.last { $0.speaker == .them }
        if let theirs, isRealLine(theirs) { return theirs }
        return recent.last(where: isRealLine) ?? theirs ?? newest
    }

    /// Stored messages with the lines still being said, in time order. A live
    /// line is dropped once its speaker has a stored line that starts no
    /// earlier or that runs past its start: between the key press and the
    /// read it may have become final, alone or merged into the line before.
    public static func merging(live: [StoredMessage], into stored: [StoredMessage]) -> [StoredMessage] {
        let pending = live.filter { line in
            !stored.contains {
                $0.kind == .utterance && $0.speaker == line.speaker && ($0.startedAt >= line.startedAt || $0.endedAt > line.startedAt)
            }
        }
        return (stored + pending).sorted { $0.startedAt < $1.startedAt }
    }

    /// What the files are searched for when a hotkey is pressed: the last
    /// few lines by either side, so one short line still finds its pages.
    public static func recentLines(in messages: [StoredMessage]) -> String {
        let spoken = messages.filter { $0.kind == .utterance }
        guard let newest = spoken.last else { return "" }
        let earliest = newest.startedAt.addingTimeInterval(-Budgets.questionLookBack.seconds)
        return spoken.filter { $0.startedAt >= earliest }.suffix(Budgets.retrievalLines).map(\.text).joined(separator: "\n")
    }

    private static func isRealLine(_ message: StoredMessage) -> Bool {
        message.text.split { !$0.isLetter && !$0.isNumber }.count >= Budgets.questionMinimumWords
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
