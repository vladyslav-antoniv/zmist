import SwiftUI
import ZmistCore

/// Screen 5: topic, materials for this conversation, "record only", start;
/// past conversations below.
struct NewConversationView: View {
    let spaceId: Int64
    let dependencies: ReadyDependencies
    let onOpen: (SpaceRoute) -> Void

    @State private var space: Space?
    @State private var topic = ""
    @State private var recordOnly = false
    @State private var past: LoadState<[ConversationSummary]> = .loading
    @State private var isStarting = false
    @State private var pending = PendingMaterials()
    @State private var spaceMaterials: MaterialsModel?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing) {
                SectionHeader(title: "Topic")
                TextField("What is this conversation about?", text: $topic, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...4)
                PendingMaterialsSection(pending: pending, budgetLeft: budgetLeft)
                Card {
                    Toggle(isOn: $recordOnly) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Record only")
                            Text("Zmist stays silent until you press ⌘M").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.switch).tint(Color.zmistAccent)
                }
                startButton
                if let error = dependencies.recording.startError {
                    WarningBox {
                        Text("Recording did not start").font(.headline)
                        Text(error).font(.caption)
                    }
                }
                pastConversations
            }
            .padding()
        }
        .navigationTitle(space?.name ?? "")
        .task { await load() }
    }

    private var startButton: some View {
        Button { start() } label: {
            HStack {
                Circle().fill(Color.zmistAccent).frame(width: 12, height: 12)
                Text("Start recording").font(.title3.bold())
                Spacer()
                Text("⌘R").font(.title3.bold())
            }
            .padding()
            .foregroundStyle(Color(nsColor: .windowBackgroundColor))
            .background(RoundedRectangle(cornerRadius: Layout.cardCorner).fill(Color.primary))
        }
        .buttonStyle(.plain)
        .keyboardShortcut("r", modifiers: .command)
        .disabled(space == nil || isStarting || dependencies.recording.isRecording)
    }

    @ViewBuilder private var pastConversations: some View {
        switch past {
        case .loading:
            EmptyView()
        case .failed(let reason):
            WarningBox {
                Text("Past conversations could not be read").font(.headline)
                Text(reason).font(.caption)
                Button("Try again") { Task { await load() } }
            }
        case .loaded(let rows):
            if !rows.isEmpty {
                SectionHeader(title: "Past conversations")
                ForEach(rows) { row in
                    Button { if let id = row.conversation.id { onOpen(.conversation(id)) } } label: {
                        Card {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(row.conversation.topic.isEmpty ? String(localized: "No topic") : row.conversation.topic)
                                    Text(row.conversation.startedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var budgetLeft: Int? {
        guard let spaceMaterials, spaceMaterials.isLoaded, spaceMaterials.problem == nil else { return nil }
        return Budgets.readsInFullTokens - spaceMaterials.readsInFullUsed
    }

    private func load() async {
        do {
            space = try await dependencies.spaceStore.space(id: spaceId)
            if let space { recordOnly = space.recordOnlyByDefault }
            let materials = dependencies.materials.model(owner: .space(spaceId), spaceId: spaceId)
            spaceMaterials = materials
            await materials.reload()
            past = .loaded(try await dependencies.conversationStore.pastConversations(spaceId: spaceId))
        } catch {
            past = .failed(String(describing: error))
        }
    }

    private func start() {
        guard let space, !isStarting else { return }
        isStarting = true
        Task {
            if await dependencies.recording.startRecording(space: space, topic: topic, recordOnly: recordOnly, materials: pending.sources) != nil {
                pending.clear()
                onOpen(.activeRecording)
            }
            isStarting = false
        }
    }
}
