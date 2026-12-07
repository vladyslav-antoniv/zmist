import SwiftUI
import ZmistCore

/// Screen 7: a quick or detailed answer with its label and sources.
struct AnswerCardView: View {
    let card: AnswerCard
    /// «Try again» (`nil`) or «Answer with Sonnet» on a failed card.
    let onAgain: (DetailedModel?) -> Void
    @Environment(\.materialServices) private var services
    @State private var preview: SourceSelection?
    @State private var inspecting = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.caption.bold()).foregroundStyle(Color.zmistAccent)
                switch card.state {
                case .failed(let failure):
                    if !visibleText.isEmpty { AnswerText(text: visibleText) }
                    AnswerFailureText(failure: failure, kind: card.kind, model: card.model, onAgain: onAgain)
                case .stopped where card.text.isEmpty:
                    Text("Answer stopped").foregroundStyle(.secondary)
                default:
                    AnswerText(text: visibleText)
                    if card.isCutShort {
                        HStack {
                            Text("The answer was cut short.").foregroundStyle(.secondary)
                            Button("Try again") { onAgain(nil) }.buttonStyle(.link).foregroundStyle(Color.zmistAccent)
                        }
                        .font(.caption)
                    }
                }
                if !card.sources.isEmpty {
                    SourceChips(tags: card.sources) { tag in
                        preview = SourceSelection(tag: tag, quote: card.citations.first { PageAssemblerSource.tag($0.source) == tag }?.citedText)
                    }
                }
                if card.kind == .detailed, card.messageId != nil {
                    Button("How the answer was built") { inspecting = true }.buttonStyle(.link).font(.caption)
                }
            }
        }
        .sheet(item: $preview) { selection in
            if let services { SourcePreviewView(tag: selection.tag, quote: selection.quote, services: services) }
        }
        .sheet(isPresented: $inspecting) {
            if let services, let id = card.messageId { AnswerInspectorView(messageId: id, database: services.database) }
        }
    }

    private var visibleText: String {
        PageTagParser.visibleText(card.text)
    }

    private var label: String {
        var parts = [card.kind == .quick ? String(localized: "Quick") : String(localized: "Detailed"), ModelName.text(card.model)]
        if let elapsed = card.elapsed { parts.append(String(format: "%.1f s", elapsed.seconds)) }
        switch card.price {
        case .known(let cost): parts.append(cost.formatted)
        case .unknown: parts.append(String(localized: "price unknown"))
        case .none: break
        }
        if card.state == .streaming { parts.append("…") }
        return parts.joined(separator: " · ")
    }
}

/// An answer's two parts: what the materials say, then — set apart — the same
/// thing in the user's own words, ready to be said out loud.
struct AnswerText: View {
    let text: String

    var body: some View {
        let parts = SpokenPart.split(text)
        VStack(alignment: .leading, spacing: 8) {
            if !parts.main.isEmpty {
                Text(parts.main).textSelection(.enabled)
            }
            if let spoken = parts.spoken {
                VStack(alignment: .leading, spacing: 3) {
                    Label("In your own words", systemImage: "quote.bubble")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(spoken).fontWeight(.medium).textSelection(.enabled)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.zmistAccent.opacity(0.08))
                .overlay(alignment: .leading) { Color.zmistAccent.frame(width: 3) }
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

/// An answer read back from history.
struct StoredAnswerView: View {
    let message: StoredMessage

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 6) {
                Text(label).font(.caption.bold()).foregroundStyle(Color.zmistAccent)
                AnswerText(text: message.text)
                if let sources = message.sources, !sources.isEmpty {
                    SourceChips(tags: sources) { _ in }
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

enum SourceLabel {
    static func text(_ tag: PageTag) -> String { String(localized: "file \(tag.fileId), p. \(tag.pageNumber)") }
}

struct SourceSelection: Identifiable {
    let tag: PageTag
    let quote: String?
    var id: String { tag.description }
}

enum PageAssemblerSource {
    /// `zmist://f1/15` → f1:15.
    static func tag(_ source: String) -> PageTag? {
        PageTagParser.parseList(source.replacingOccurrences(of: "zmist://", with: "").replacingOccurrences(of: "/", with: ":")).first
    }
}

/// Screen 24: «Note.pdf, p. 12, 15 · Slides, slide 4» as tappable chips.
struct SourceChips: View {
    let tags: [PageTag]
    let onOpen: (PageTag) -> Void
    @Environment(\.materialServices) private var services
    @State private var names: [Int64: String] = [:]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                Button { onOpen(tag) } label: {
                    Text(names[tag.fileId].map { "\($0), p. \(tag.pageNumber)" } ?? SourceLabel.text(tag))
                        .font(.caption).lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Color.secondary.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
        }
        .task {
            if let services, let loaded = try? await services.sources.fileNames() { names = loaded }
        }
    }
}

struct AnswerFailureText: View {
    let failure: AnswerFailure
    let kind: AnswerKind
    let model: ClaudeModel
    let onAgain: (DetailedModel?) -> Void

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
            VStack(alignment: .leading, spacing: 4) {
                Text("Claude is busy. Try again in a moment.")
                HStack {
                    Button("Try again") { onAgain(nil) }.buttonStyle(.link)
                    if kind == .detailed, model == .opus {
                        Button("Answer with Sonnet") { onAgain(.sonnet) }.buttonStyle(.link)
                    }
                }
                .foregroundStyle(Color.zmistAccent)
            }
        case .claude(.unreachable):
            VStack(alignment: .leading, spacing: 4) {
                Text("No internet. Recording continues; answers are off.")
                Button("Try again") { onAgain(nil) }.buttonStyle(.link).foregroundStyle(Color.zmistAccent)
            }
        case .claude(let error): Text("Claude refused the request: \(String(describing: error))")
        case .refused(.haikuTooLarge): Text("The materials are too large for a quick answer. Switch some files to «searched».")
        case .refused(.declinedByClaude):
            VStack(alignment: .leading, spacing: 4) {
                Text("Claude declined to answer this.")
                Button("Try again") { onAgain(nil) }.buttonStyle(.link).foregroundStyle(Color.zmistAccent)
            }
        case .refused(let refusal): Text("Zmist refused to send the request: \(String(describing: refusal))")
        case .storage(let reason): Text("The answer could not be saved: \(reason)")
        case .noAnswer:
            VStack(alignment: .leading, spacing: 4) {
                Text("Claude stopped without an answer.")
                Button("Try again") { onAgain(nil) }.buttonStyle(.link).foregroundStyle(Color.zmistAccent)
            }
        }
    }
}
