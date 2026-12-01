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
                    SpaceEditorView(store: dependencies.spaceStore, spaceId: spaceId) {
                        path.removeAll()
                        Task { await spaces?.reload() }
                    }
                case .newConversation(let spaceId):
                    NewConversationPlaceholderView(spaceId: spaceId)
                }
            }
        }
        .task {
            if spaces == nil { spaces = dependencies.makeSpacesListModel() }
        }
    }
}

enum SpaceRoute: Hashable {
    case settings(Int64)
    case newConversation(Int64)
}
