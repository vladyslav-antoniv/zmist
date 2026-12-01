import SwiftUI
import ZmistCore

@main
struct ZmistApp: App {
    @State private var dependencies = AppDependencies.live()

    var body: some Scene {
        WindowGroup("Zmist", id: "main") {
            RootView(dependencies: dependencies)
                .frame(minWidth: Layout.panelWidth, idealWidth: Layout.panelWidth, minHeight: Layout.minPanelHeight)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: Layout.panelWidth, height: Layout.defaultPanelHeight)

        MenuBarExtra {
            if case .ready(let ready) = dependencies {
                MenuBarContent(recording: ready.recording, screenshots: ready.screenshots)
            }
        } label: {
            if case .ready(let ready) = dependencies {
                MenuBarLabel(recording: ready.recording)
            } else {
                Image(systemName: "text.bubble")
            }
        }

        Settings {
            if case .ready(let ready) = dependencies {
                SettingsWindow(dependencies: ready)
            }
        }
    }
}
