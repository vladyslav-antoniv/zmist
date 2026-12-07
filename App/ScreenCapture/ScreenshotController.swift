import AppKit
import SwiftUI
import ZmistCore

/// The screenshot keys and the floating panel (screens 8 and 10).
@MainActor
final class ScreenshotController {
    private let recording: RecordingController
    private let screenshotter: any Screenshotter
    private let folders: MaterialFolders
    private let settings: any SettingsStore
    private var panel: FloatingPanel?
    private var selector: RegionSelector?

    init(recording: RecordingController, screenshotter: any Screenshotter, folders: MaterialFolders, settings: any SettingsStore) {
        self.recording = recording
        self.screenshotter = screenshotter
        self.folders = folders
        self.settings = settings
    }

    func captureFullScreen() {
        do {
            capture(.fullScreen(includeZmist: try settings.loadSettings().screenshotIncludesZmist))
        } catch {
            recording.active?.report(.screenshot(String(localized: "Settings could not be read: \(String(describing: error))")))
        }
    }

    /// Lets the user drag a rectangle, then captures it.
    func captureRegion() {
        let selector = RegionSelector { [weak self] rect in
            self?.selector = nil
            guard let rect else { return }
            self?.capture(.region(rect))
        }
        self.selector = selector
        selector.show()
    }

    func toggleFloatingPanel() {
        if let panel {
            panel.close()
            self.panel = nil
            return
        }
        let panel = FloatingPanel(recording: recording)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func capture(_ kind: ScreenshotKind) {
        guard let model = recording.active else { return }
        Task {
            do {
                let image = try await screenshotter.capture(kind)
                await model.attachImage(try PendingImageMaker.make(from: image), kind: .screenshot, saveTo: folders)
            } catch {
                model.report(.screenshot(String(describing: error)))
            }
        }
    }
}

/// Three lines over a full-screen presentation (screen 10). It floats above
/// every app and space and never takes the focus.
final class FloatingPanel: NSPanel {
    init(recording: RecordingController) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Layout.panelWidth, height: 110),
                   styleMask: [.nonactivatingPanel, .titled, .closable, .utilityWindow, .hudWindow], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isFloatingPanel = true
        hidesOnDeactivate = false
        title = "Zmist"
        contentView = NSHostingView(rootView: FloatingLines(recording: recording))
        if let screen = NSScreen.main {
            setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - frame.width - 20, y: screen.visibleFrame.maxY - frame.height - 20))
        }
    }
}

private struct FloatingLines: View {
    let recording: RecordingController

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let model = recording.active {
                let lines = model.floatingLines
                Text(lines.question ?? String(localized: "No question yet")).lineLimit(1).foregroundStyle(.secondary)
                Text(lines.answer ?? "—").lineLimit(2).bold()
                Text(model.isRecording ? String(localized: "● Recording") : String(localized: "Not recording"))
                    .font(.caption).foregroundStyle(model.isRecording ? Color.zmistAccent : .secondary)
            } else {
                Text("Not recording").foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A transparent window over the screen under the mouse: drag to choose a
/// region, Esc to cancel. The result is in AppKit screen points.
@MainActor
final class RegionSelector: NSObject {
    private var window: NSPanel?
    private let completion: @MainActor (CGRect?) -> Void

    init(completion: @escaping @MainActor (CGRect?) -> Void) {
        self.completion = completion
    }

    func show() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            completion(nil)
            return
        }
        let window = SelectionPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .screenSaver
        // Over a full-screen presentation, on its own Space; Zmist is not
        // brought forward, so macOS does not switch to Zmist's Space.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.backgroundColor = NSColor.black.withAlphaComponent(0.15)
        window.isOpaque = false
        let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size)) { [weak self] rect in
            window.orderOut(nil)
            self?.window = nil
            self?.completion(rect.map { $0.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY) })
        }
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        self.window = window
    }

    /// Borderless windows refuse to become key; this one must, or Esc goes
    /// to the window behind it.
    private final class SelectionPanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private final class SelectionView: NSView {
        private var start: NSPoint?
        private var current: NSRect?
        private let finish: @MainActor (CGRect?) -> Void

        init(frame: NSRect, finish: @escaping @MainActor (CGRect?) -> Void) {
            self.finish = finish
            super.init(frame: frame)
        }

        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }

        /// Zmist is not the active app: the first click starts the drag.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// A crosshair, so it is plain that a region is being chosen.
        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func mouseDown(with event: NSEvent) { start = convert(event.locationInWindow, from: nil) }

        override func mouseDragged(with event: NSEvent) {
            guard let start else { return }
            let point = convert(event.locationInWindow, from: nil)
            current = NSRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y))
            needsDisplay = true
        }

        override func mouseUp(with event: NSEvent) {
            guard let current, current.width > 4, current.height > 4 else { return finish(nil) }
            finish(current)
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { finish(nil) }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let current else { return }
            NSColor.white.withAlphaComponent(0.25).setFill()
            current.fill()
            NSColor.systemRed.setStroke()
            NSBezierPath(rect: current).stroke()
        }
    }
}
