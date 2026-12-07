import AppKit
import SwiftUI
import ZmistCore

/// Screen 13 «After the call», above the finished conversation.
struct AfterCallView: View {
    let model: AfterCallModel
    let onExport: () -> Void
    @State private var copied: Bool?
    @Environment(\.callControls) private var callControls

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.spacing) {
            Card { summary }
            Button { copy(includeAnswers: false) } label: { Text("Copy conversation").frame(maxWidth: .infinity) }
                .buttonStyle(PrimaryButtonStyle())
            HStack {
                Button { copy(includeAnswers: true) } label: { Text("Copy with Zmist's answers").frame(maxWidth: .infinity) }
                    .buttonStyle(SecondaryButtonStyle())
                Button("Export JSON", action: onExport).buttonStyle(SecondaryButtonStyle()).keyboardShortcut("e", modifiers: .command)
            }
            if copied == true { Text("Copied").font(.caption).foregroundStyle(.secondary) }
            if !model.files.isEmpty {
                SectionHeader(title: "Files of this conversation")
                ForEach(model.files) { file in
                    Card {
                        HStack {
                            Text(file.name).lineLimit(1)
                            Spacer()
                            Button("Into the space") { Task { await model.moveToSpace(fileId: file.id ?? -1) } }
                                .buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }
            }
            if let problem = model.problem { Text(problem).font(.caption).foregroundStyle(Color.zmistAccent) }
        }
        .task { await model.loadFiles() }
    }

    @ViewBuilder private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Summary").font(.caption.bold()).foregroundStyle(Color.zmistAccent)
            switch model.summary {
            case .notWritten:
                Button("Write summary") { Task { await model.writeSummary() } }
                    .buttonStyle(.link)
                    .help(summaryKeys)
                Text("Haiku writes it only when you ask; it is billed like an answer.").font(.caption).foregroundStyle(.secondary)
            case .writing:
                ProgressView().controlSize(.small)
            case .written(let text):
                Text(text).textSelection(.enabled)
            case .failed(let reason):
                Text(reason).font(.caption).foregroundStyle(Color.zmistAccent)
                Button("Try again") { Task { await model.writeSummary() } }.buttonStyle(.link)
            }
        }
    }

    private var summaryKeys: String {
        guard let callControls else { return "" }
        return HotkeyTable.keysText(for: .summary, hands: callControls.hotkeys.hands)
    }

    private func copy(includeAnswers: Bool) {
        Task {
            do {
                let text = try await model.copyText(includeAnswers: includeAnswers)
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(text, forType: .string)
            } catch {
                copied = false
            }
        }
    }
}
