import SwiftUI
import ZmistCore

/// Screen 14 «History»: the space's conversations with search.
struct HistoryView: View {
    let model: HistoryModel
    let dependencies: ReadyDependencies
    let onOpen: (Int64) -> Void
    @State private var exportProblem: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing) {
                TextField("Search in conversations…", text: $model.query)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .onChange(of: model.query) { Task { await model.reload() } }
                if let problem = model.problem ?? exportProblem {
                    WarningBox {
                        Text("Something went wrong").font(.headline)
                        Text(problem).font(.caption)
                        Button("Try again") { Task { await model.reload() } }
                    }
                }
                if model.isLoaded, model.rows.isEmpty {
                    Text(model.query.isEmpty ? "No conversations yet" : "Nothing found").foregroundStyle(.secondary)
                }
                ForEach(model.rows) { row in
                    Button { if let id = row.id { onOpen(id) } } label: { HistoryRowCard(row: row) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Open") { if let id = row.id { onOpen(id) } }
                            Button("JSON") { export(row) }
                            Button("Delete", role: .destructive) { if let id = row.id { Task { await model.delete(conversationId: id) } } }
                        }
                }
            }
            .padding()
        }
        .background { Button("") { searchFocused = true }.keyboardShortcut("f", modifiers: .command).hidden() }
        .task { await model.reload() }
    }

    private func export(_ row: HistoryRow) {
        guard let id = row.id else { return }
        Task {
            exportProblem = await ConversationExporter.export(conversationId: id, topic: row.conversation.topic,
                                                              database: dependencies.database, settings: dependencies.settings)
        }
    }
}

private struct HistoryRowCard: View {
    let row: HistoryRow

    var body: some View {
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.conversation.topic.isEmpty ? String(localized: "No topic") : row.conversation.topic)
                    Text(details).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
        }
    }

    private var details: String {
        var parts = [String(localized: "\(row.utteranceCount) lines")]
        if let duration = row.duration { parts.append(String(localized: "\(Int(duration.seconds / 60)) min")) }
        parts.append(row.conversation.recordOnly ? String(localized: "record only") : String(localized: "\(row.answerCount) answers"))
        parts.append(row.cost.formatted)
        return parts.joined(separator: " · ")
    }
}
