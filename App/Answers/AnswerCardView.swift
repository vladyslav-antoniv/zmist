import SwiftUI
import ZmistCore

/// Screen 7: a quick or detailed answer with its label and sources.
struct AnswerCardView: View {
    let card: AnswerCard

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.caption.bold()).foregroundStyle(Color.zmistAccent)
                switch card.state {
                case .failed(let failure):
                    AnswerFailureText(failure: failure)
                case .stopped where card.text.isEmpty:
                    Text("Answer stopped").foregroundStyle(.secondary)
                default:
                    Text(visibleText).textSelection(.enabled)
                }
                if !card.sources.isEmpty {
                    Text(card.sources.map(SourceLabel.text).joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// While streaming, a half-written page tag is hidden.
    private var visibleText: String {
        guard card.state == .streaming, let tag = card.text.firstIndex(of: "⟦") else { return card.text }
        return String(card.text[..<tag])
    }

    private var label: String {
        var parts = [card.kind == .quick ? String(localized: "Quick") : String(localized: "Detailed"), ModelName.text(card.model)]
        if let elapsed = card.elapsed { parts.append(String(format: "%.1f s", elapsed.seconds)) }
        if let cost = card.cost { parts.append(cost.formatted) }
        if card.state == .streaming { parts.append("…") }
        return parts.joined(separator: " · ")
    }
}

/// An answer read back from history.
struct StoredAnswerView: View {
    let message: StoredMessage

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.caption.bold()).foregroundStyle(Color.zmistAccent)
                Text(message.text).textSelection(.enabled)
                if let sources = message.sources, !sources.isEmpty {
                    Text(sources.map(SourceLabel.text).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var label: String {
        let kind = message.kind == .quickAnswer ? String(localized: "Quick") : String(localized: "Detailed")
        return [kind, message.model.map(ModelName.text)].compactMap { $0 }.joined(separator: " · ")
    }
}

enum ModelName {
    static func text(_ model: ClaudeModel) -> String {
        switch model {
        case .haiku: "Haiku 5.5"
        case .sonnet: "Sonnet 5.5"
        case .opus: "Opus 5.5"
        }
    }
}

/// Until stage 4 names files, a source reads as its tag.
enum SourceLabel {
    static func text(_ tag: PageTag) -> String { String(localized: "file \(tag.fileId), p. \(tag.pageNumber)") }
}

struct AnswerFailureText: View {
    let failure: AnswerFailure

    var body: some View {
        switch failure {
        case .noQuestion: Text("I don't see a question — type it.")
        case .dailyLimitReached: Text("The daily limit is reached. Recording continues; answers are off.")
        case .claude(.missingKey), .claude(.invalidKey):
            VStack(alignment: .leading, spacing: 4) {
                Text("The Claude key does not work. Recording continues.")
                SettingsLink { Text("Check the key in Settings →") }.buttonStyle(.link).foregroundStyle(Color.zmistAccent)
            }
        case .claude(.balanceEmpty), .claude(.spendCapReached):
            VStack(alignment: .leading, spacing: 4) {
                Text("The Claude balance is empty. The conversation is still recorded; no answers.")
                if let console = ExternalLinks.anthropicBilling {
                    Link("Top up in the Anthropic console →", destination: console).foregroundStyle(Color.zmistAccent)
                }
            }
        case .claude(.overloaded), .claude(.rateLimited), .claude(.serverError):
            Text("Claude is busy. Try again in a moment.")
        case .claude(.unreachable): Text("No internet. Recording continues; answers are off.")
        case .claude(let error): Text("Claude refused the request: \(String(describing: error))")
        case .refused(.haikuTooLarge): Text("The materials are too large for a quick answer. Switch some files to «searched».")
        case .refused(let refusal): Text("Zmist refused to send the request: \(String(describing: refusal))")
        case .storage(let reason): Text("The answer could not be saved: \(reason)")
        }
    }
}
