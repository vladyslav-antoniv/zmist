import AppKit
import SwiftUI
import ZmistCore

/// Screen 24 «Source preview»: the original page with the quote marked.
struct SourcePreviewView: View {
    let tag: PageTag
    let quote: String?
    let services: MaterialServices
    @State private var source: SourceDirectory.SourcePage?
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.spacing) {
                    if let source {
                        Text("\(source.fileName), p. \(tag.pageNumber)").font(.headline)
                        if let url = source.imageURL, let image = NSImage(contentsOf: url) {
                            Image(nsImage: image).resizable().scaledToFit()
                        }
                        Text(highlighted(source.page.text)).textSelection(.enabled)
                        if let original = source.originalURL {
                            Button("Open the original in Preview →") { NSWorkspace.shared.open(original) }
                                .buttonStyle(.link).foregroundStyle(Color.zmistAccent)
                        }
                    } else if let problem {
                        Text(problem).foregroundStyle(Color.zmistAccent)
                    } else {
                        ProgressView()
                    }
                }
                .padding()
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: Layout.panelWidth, height: 520)
        .task {
            do {
                source = try await services.sources.page(tag)
                if source == nil { problem = String(localized: "This page no longer exists.") }
            } catch {
                problem = String(describing: error)
            }
        }
    }

    private func highlighted(_ text: String) -> AttributedString {
        var attributed = AttributedString(text)
        if let quote, let range = QuoteLocator.range(of: quote, in: text),
           let lower = AttributedString.Index(range.lowerBound, within: attributed),
           let upper = AttributedString.Index(range.upperBound, within: attributed) {
            attributed[lower..<upper].backgroundColor = .yellow.opacity(0.4)
        }
        return attributed
    }
}

/// Screen 25 «How the answer was built»: each paid step from usage_log.
struct AnswerInspectorView: View {
    let messageId: Int64
    let database: AppDatabase
    @State private var steps: [AnswerBuildStep] = []
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.spacing) {
            HStack {
                Text("How the answer was built").font(.headline)
                Spacer()
                Text(steps.reduce(Money.zero) { $0 + $1.price }.formatted).foregroundStyle(.secondary)
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { _, step in
                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title(step.step))
                            Text("\(step.model) · in \(step.usage.inputTokens) · cache read \(step.usage.cacheReadTokens) · cache write \(step.usage.cacheWriteTokens) · out \(step.usage.outputTokens)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(String(format: "%.1f s", Double(step.milliseconds) / 1_000)) · \(step.price.formatted)")
                    }
                }
            }
            if let problem { Text(problem).foregroundStyle(Color.zmistAccent) }
            Button("Copy report") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(steps.map { "\($0.step.rawValue)\t\($0.model)\t\($0.usage.inputTokens)\t\($0.usage.outputTokens)\t\($0.price.formatted)" }.joined(separator: "\n"), forType: .string)
            }
            .buttonStyle(SecondaryButtonStyle())
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding()
        .frame(width: Layout.panelWidth)
        .task {
            do { steps = try await AnswerBuildLog.steps(messageId: messageId, database: database) } catch { problem = String(describing: error) }
        }
    }

    private func title(_ step: UsageStep) -> LocalizedStringKey {
        switch step {
        case .pageSelection: "Page selection"
        case .detailedAnswer: "Answer"
        case .quickAnswer: "Quick answer"
        default: LocalizedStringKey(step.rawValue)
        }
    }
}
