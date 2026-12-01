import Foundation

/// Who said a line, as copies and exports name it.
enum MessageLabel {
    static func text(for message: StoredMessage, otherSideLabel: String) -> String {
        switch message.kind {
        case .utterance: message.speaker == .me ? String(localized: "Me") : otherSideLabel
        case .typedQuestion: String(localized: "Typed question")
        case .quickAnswer: String(localized: "Quick answer")
        case .detailedAnswer: String(localized: "Detailed answer")
        }
    }

    /// `me`, `them`, `question` or `zmist` (docs/contracts/json-export.md).
    static func who(_ message: StoredMessage) -> String {
        switch message.kind {
        case .utterance: message.speaker == .me ? "me" : "them"
        case .typedQuestion: "question"
        case .quickAnswer, .detailedAnswer: "zmist"
        }
    }
}

/// Screen 13: "Copy conversation" and "Copy with Zmist's answers".
public enum ConversationText {
    /// One line per message: `[09:31] Викладач: text`, in time order.
    public static func plain(_ messages: [StoredMessage], otherSideLabel: String, includeAnswers: Bool,
                             timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return messages
            .filter { includeAnswers || $0.kind == .utterance }
            .sorted { ($0.startedAt, $0.id ?? 0) < ($1.startedAt, $1.id ?? 0) }
            .map { "[\(formatter.string(from: $0.startedAt))] \(MessageLabel.text(for: $0, otherSideLabel: otherSideLabel)): \($0.text)" }
            .joined(separator: "\n")
    }
}
