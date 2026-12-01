import SwiftUI
import ZmistCore

@main
struct ZmistApp: App {
    @State private var dependencies = AppDependencies.live()

    var body: some Scene {
        WindowGroup("Zmist") {
            RootView(dependencies: dependencies)
                .frame(minWidth: Layout.panelWidth, idealWidth: Layout.panelWidth, minHeight: Layout.minPanelHeight)
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: Layout.panelWidth, height: Layout.defaultPanelHeight)

        Settings {
            if case .ready(let ready) = dependencies {
                SettingsWindow(dependencies: ready)
            }
        }
    }
}
