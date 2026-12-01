import SwiftUI
import ZmistCore

/// Screen 16: recording state and the few things worth doing from the menu bar.
struct MenuBarContent: View {
    let recording: RecordingController
    let screenshots: ScreenshotController
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if let model = recording.active, model.isRecording {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("● Recording \(ElapsedFormat.text(model.elapsed(at: context.date))) · \(model.totalCost(at: context.date)?.formatted ?? "…")")
            }
            Button("Stop recording") { Task { await recording.stopRecording() } }
                .keyboardShortcut("r", modifiers: .command)
            Divider()
        }
        Button("Show Zmist") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button("Floating panel") { screenshots.toggleFloatingPanel() }
        Button("Screenshot") { screenshots.captureFullScreen() }.disabled(recording.active == nil)
        Divider()
        Button("Settings…") { openSettings() }.keyboardShortcut(",", modifiers: .command)
        Button("Check for updates") {}.disabled(true)
        Button("Quit Zmist") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
    }
}

/// The menu bar icon: a red dot while recording, even with the window closed.
struct MenuBarLabel: View {
    let recording: RecordingController

    var body: some View {
        Image(systemName: recording.isRecording ? "record.circle.fill" : "text.bubble")
    }
}
