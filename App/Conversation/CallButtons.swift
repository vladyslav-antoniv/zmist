import SwiftUI
import ZmistCore

/// What the window needs to do what the call keys do.
struct CallControls {
    let screenshots: ScreenshotController
    let hotkeys: HotkeyRegistrar
}

private struct CallControlsKey: EnvironmentKey {
    static let defaultValue: CallControls? = nil
}

extension EnvironmentValues {
    var callControls: CallControls? {
        get { self[CallControlsKey.self] }
        set { self[CallControlsKey.self] = newValue }
    }
}

/// Screen 6: every call key as a button, for the mouse. Each one does what
/// its key does, and its tooltip names the key.
struct CallButtonsRow: View {
    let model: ConversationModel
    let controls: CallControls

    var body: some View {
        HStack(spacing: 2) {
            button(.quickAnswer, String(localized: "Quick answer"), symbol: "bolt") {
                Task { await model.askFromHotkey(.quick) }
            }
            button(.detailedAnswer, String(localized: "Detailed answer"), symbol: "text.magnifyingglass") {
                Task { await model.askFromHotkey(.detailed) }
            }
            Divider().frame(height: 16).padding(.horizontal, 4)
            button(.fullScreenshot, String(localized: "Screenshot"), symbol: "camera.viewfinder") {
                controls.screenshots.captureFullScreen()
            }
            button(.regionScreenshot, String(localized: "Region screenshot"), symbol: "rectangle.dashed") {
                controls.screenshots.captureRegion()
            }
            button(.floatingPanel, String(localized: "Floating panel"), symbol: "pip") {
                controls.screenshots.toggleFloatingPanel()
            }
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal)
        .padding(.top, 6)
    }

    private func button(_ action: HotkeyAction, _ name: String, symbol: String, perform: @escaping () -> Void) -> some View {
        let keys = HotkeyTable.keysText(for: action, hands: controls.hotkeys.hands)
        return Button(action: perform) {
            Image(systemName: symbol).frame(width: 26, height: 22)
        }
        .help(keys.isEmpty ? name : "\(name) · \(keys)")
        .accessibilityLabel(name)
    }
}

/// The Settings window from any screen of the main window.
struct SettingsToolbarItem: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem {
            SettingsLink { Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly) }
                .help("Settings")
        }
    }
}
