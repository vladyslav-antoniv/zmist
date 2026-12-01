import SwiftUI
import ZmistCore

/// Screen 3: the spaces. Row → new conversation; gear → space settings.
struct SpacesListView: View {
    let model: SpacesListModel
    let onNavigate: (SpaceRoute) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing) {
                SectionHeader(title: "Spaces")
                content
                if let error = model.lastActionError {
                    Text(error).font(.caption).foregroundStyle(Color.zmistAccent)
                }
            }
            .padding()
        }
        .navigationTitle("Zmist")
        .toolbar {
            ToolbarItem { Text("⌘K").foregroundStyle(.secondary) }
        }
        .task { await model.reload() }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().frame(maxWidth: .infinity)
        case .failed(let reason):
            WarningBox {
                Text("Spaces could not be read").font(.headline)
                Text(reason).font(.caption)
                Button("Try again") { Task { await model.reload() } }
            }
        case .loaded(let rows):
            ForEach(rows) { summary in
                SpaceRow(summary: summary, onNavigate: onNavigate)
            }
            newSpaceRow
            if rows.isEmpty {
                SectionHeader(title: "No spaces yet")
                Card(dashed: true) {
                    VStack(spacing: Layout.spacing) {
                        Text("Create the first space: describe what goes into it, and add files or text")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        SpaceTemplateChips { template in create(template) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var newSpaceRow: some View {
        Button { create(.empty) } label: {
            Card(dashed: true) {
                HStack {
                    Image(systemName: "plus").frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.15)))
                    Text("New space").foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func create(_ template: SpaceTemplate) {
        Task {
            if let space = await model.createSpace(template.makeSpace()), let id = space.id {
                onNavigate(.settings(id))
            }
        }
    }
}

private struct SpaceRow: View {
    let summary: SpaceSummary
    let onNavigate: (SpaceRoute) -> Void

    var body: some View {
        Card {
            HStack {
                Button {
                    if let id = summary.space.id { onNavigate(.newConversation(id)) }
                } label: {
                    HStack {
                        SpaceIconView(icon: summary.space.icon)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(summary.space.name)
                            Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    if let id = summary.space.id { onNavigate(.settings(id)) }
                } label: {
                    Image(systemName: "gearshape.fill").frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.15)))
                }
                .buttonStyle(.plain)
                .help("Space settings")
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if summary.space.workTools { parts.append(String(localized: "Jira, Figma")) }
        parts.append(String(localized: "\(summary.fileCount) files"))
        parts.append(String(localized: "\(summary.conversationCount) conversations"))
        return parts.joined(separator: " · ")
    }
}
