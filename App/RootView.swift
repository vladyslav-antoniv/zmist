import SwiftUI
import ZmistCore

struct RootView: View {
    let dependencies: AppDependencies
    @State private var screen: RootScreen = .loading

    enum RootScreen {
        case loading
        case onboarding
        case main
        case settingsUnreadable(String)
    }

    var body: some View {
        switch dependencies {
        case .failed(let reason):
            ProblemView(
                title: "Zmist could not open its database",
                detail: reason,
                advice: "Quit Zmist and open it again. If this keeps happening, check that the disk is not full."
            )
        case .ready(let ready):
            Group {
                switch screen {
                case .loading:
                    ProgressView()
                case .onboarding:
                    OnboardingView(model: ready.makeOnboardingModel(), spaces: ready.makeSpacesListModel()) {
                        screen = .main
                    }
                case .main:
                    MainNavigationView(dependencies: ready)
                case .settingsUnreadable(let reason):
                    ProblemView(
                        title: "Zmist could not read its settings",
                        detail: reason,
                        advice: "Quit Zmist and open it again."
                    )
                }
            }
            .task { chooseFirstScreen(ready) }
        }
    }

    private func chooseFirstScreen(_ ready: ReadyDependencies) {
        guard case .loading = screen else { return }
        do {
            screen = try ready.settings.loadSettings().finishedOnboarding ? .main : .onboarding
        } catch {
            screen = .settingsUnreadable(String(describing: error))
        }
    }
}

/// The main window's stack: spaces → a space's settings or a new conversation.
struct MainNavigationView: View {
    let dependencies: ReadyDependencies
    @State private var path: [SpaceRoute] = []
    @State private var spaces: SpacesListModel?
    @State private var hotkeys: HotkeyRegistrar?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let spaces {
                    SpacesListView(model: spaces) { route in path.append(route) }
                } else {
                    ProgressView()
                }
            }
            .navigationDestination(for: SpaceRoute.self) { route in
                switch route {
                case .settings(let spaceId):
                    SpaceEditorView(store: dependencies.spaceStore, spaceId: spaceId, materials: dependencies.materials) {
                        path.removeAll()
                        Task { await spaces?.reload() }
                    }
                case .newConversation(let spaceId):
                    NewConversationView(spaceId: spaceId, dependencies: dependencies) { path.append($0) }
                case .activeRecording:
                    if let model = dependencies.recording.active {
                        ConversationView(model: model)
                            .toolbar {
                                if model.isRecording {
                                    Button("Stop") { Task { await dependencies.recording.stopRecording() } }
                                        .keyboardShortcut("r", modifiers: .command)
                                }
                            }
                    }
                case .conversation(let conversationId):
                    PastConversationView(conversationId: conversationId, dependencies: dependencies)
                }
            }
        }
        .environment(\.materialServices, dependencies.materials)
        .task {
            if spaces == nil { spaces = dependencies.makeSpacesListModel() }
            if hotkeys == nil {
                let registrar = HotkeyRegistrar(recording: dependencies.recording, screenshots: dependencies.screenshots)
                registrar.apply(hands: (try? dependencies.settings.loadSettings().hotkeyHands) ?? .both)
                hotkeys = registrar
            }
        }
    }
}

enum SpaceRoute: Hashable {
    case settings(Int64)
    case newConversation(Int64)
    case activeRecording
    case conversation(Int64)
}

/// A finished conversation, read back from the database.
struct PastConversationView: View {
    let conversationId: Int64
    let dependencies: ReadyDependencies
    @State private var model: ConversationModel?
    @State private var problem: String?

    var body: some View {
        Group {
            if let model {
                ConversationView(model: model)
            } else if let problem {
                ProblemView(title: "This conversation could not be read", detail: problem, advice: "Try again later.")
            } else {
                ProgressView()
            }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            let conversation = try await dependencies.conversationStore.conversation(id: conversationId)
            let space = try await dependencies.spaceStore.space(id: conversation.spaceId)
            let loaded = ConversationModel(conversation: conversation, store: dependencies.conversationStore,
                                           otherSideLabel: space?.otherSideLabel ?? Space.defaultOtherSideLabel)
            if let space {
                loaded.answers = dependencies.recording.makeAnswerCoordinator(for: conversation, space: space)
            }
            model = loaded
        } catch {
            problem = String(describing: error)
        }
    }
}
