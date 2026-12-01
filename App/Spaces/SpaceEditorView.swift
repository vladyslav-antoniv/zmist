import SwiftUI
import ZmistCore

/// Screen 4 «Space settings»: icon, name, description, "about me", model.
/// Materials and the remaining switches join in stage 4.
struct SpaceEditorView: View {
    let store: any SpaceStore
    let spaceId: Int64
    let materials: MaterialServices
    let onDeleted: () -> Void

    @State private var space: Space?
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Layout.spacing) {
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(Color.zmistAccent)
                }
                if let binding = Binding($space) {
                    SpaceFields(space: binding)
                    SectionHeader(title: "Materials of the space")
                    MaterialsSection(model: materials.model(owner: .space(spaceId), spaceId: spaceId), services: materials,
                                     detailedModel: binding.wrappedValue.detailedModel)
                    HStack {
                        Button("Delete space", role: .destructive) { delete() }
                            .buttonStyle(.link).foregroundStyle(Color.zmistAccent)
                        Spacer()
                        Button("Save") { save() }.buttonStyle(PrimaryButtonStyle())
                    }
                } else if problem == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .padding()
        }
        .navigationTitle(space?.name ?? "")
        .task { await load() }
    }

    private func load() async {
        do {
            guard let found = try await store.space(id: spaceId) else {
                problem = String(localized: "This space no longer exists.")
                return
            }
            space = found
        } catch {
            problem = String(describing: error)
        }
    }

    private func save() {
        guard let space else { return }
        Task {
            do {
                try await store.updateSpace(space)
                problem = nil
            } catch {
                problem = String(describing: error)
            }
        }
    }

    private func delete() {
        Task {
            do {
                try await store.deleteSpace(id: spaceId)
                onDeleted()
            } catch {
                problem = String(describing: error)
            }
        }
    }
}

private struct SpaceFields: View {
    @Binding var space: Space

    private var modelPriceNote: String {
        let sonnet = Pricing.perMillionTokens(.sonnet)
        let opus = Pricing.perMillionTokens(.opus)
        return String(localized: "Sonnet: \(sonnet.input.formatted) / \(sonnet.output.formatted), Opus: \(opus.input.formatted) / \(opus.output.formatted) per million tokens in / out")
    }

    var body: some View {
        SectionHeader(title: "Icon")
        HStack {
            ForEach(SpaceIcon.allCases, id: \.self) { icon in
                Button { space.icon = icon } label: { SpaceIconView(icon: icon, selected: icon == space.icon) }
                    .buttonStyle(.plain)
            }
        }
        SectionHeader(title: "Name")
        TextField("Name", text: $space.name).textFieldStyle(.roundedBorder)
        SectionHeader(title: "What goes into this space")
        TextEditor(text: $space.description).frame(minHeight: 70).border(Color(nsColor: .separatorColor))
        SectionHeader(title: "About me here")
        TextEditor(text: $space.aboutMe).frame(minHeight: 50).border(Color(nsColor: .separatorColor))
        SectionHeader(title: "The other side is called")
        TextField("Them", text: $space.otherSideName).textFieldStyle(.roundedBorder)
        SectionHeader(title: "Answers")
        Card {
            HStack {
                Text("Detailed model")
                Spacer()
                Picker("Detailed model", selection: $space.detailedModel) {
                    Text("Opus").tag(DetailedModel.opus)
                    Text("Sonnet").tag(DetailedModel.sonnet)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        Text(modelPriceNote).font(.caption).foregroundStyle(.secondary)
        if space.detailedModel == .opus {
            Text("Opus thinks before it answers: it takes longer, and its thinking is billed too.").font(.caption).foregroundStyle(.secondary)
        }
        Card { Toggle("“Record only” by default", isOn: $space.recordOnlyByDefault).toggleStyle(.switch).tint(Color.zmistAccent) }
        Card {
            Toggle(isOn: $space.workTools) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Jira, Confluence and Figma")
                    Text("Read-only, in detailed answers. Tokens are set in Settings.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch).tint(Color.zmistAccent)
        }
    }
}
