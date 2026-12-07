import AppKit
import SwiftUI
import ZmistCore

/// The prompter over a full-screen presentation (screen 10): the question and
/// the words to say. It floats above every app and Space, never takes the
/// focus, moves by a drag anywhere and keeps its size and place between launches.
final class FloatingPanel: NSPanel {
    private static let frameName = "FloatingPanel"
    /// False until the panel has a place: a saved one, or its first opening.
    private var isPlaced = false

    init(recording: RecordingController) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: Layout.floatingPanelWidth, height: Layout.floatingPanelHeight),
                   styleMask: [.nonactivatingPanel, .titled, .closable, .resizable, .utilityWindow, .hudWindow],
                   backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        title = "Zmist"
        contentMinSize = Layout.floatingPanelMinSize
        let hosting = NSHostingView(rootView: FloatingLines(recording: recording) { [weak self] height in
            self?.textNeeds(contentHeight: height)
        })
        // The window's size is the user's and `grow`'s, not the content's.
        hosting.sizingOptions = []
        contentView = hosting
        isPlaced = setFrameUsingName(Self.frameName)
        setFrameAutosaveName(Self.frameName)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Where it was last time, or the top-right corner when that place is on
    /// no screen connected now.
    func show() {
        if let main = NSScreen.main {
            let opening = FloatingPanelGeometry.openingFrame(
                saved: isPlaced ? frame : nil, size: frame.size, visibleFrames: NSScreen.screens.map(\.visibleFrame),
                fallbackScreen: main.visibleFrame, margin: Layout.floatingPanelMargin
            )
            setFrame(opening, display: false)
            isPlaced = true
        }
        orderFrontRegardless()
    }

    /// A press on the text moves the panel; the title bar, the edges and a
    /// scroller keep their own jobs.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, pressMovesPanel(event) {
            performDrag(with: event)
            return
        }
        super.sendEvent(event)
    }

    private func pressMovesPanel(_ event: NSEvent) -> Bool {
        guard let content = contentView, let frameView = content.superview else { return false }
        let inner = content.bounds.insetBy(dx: Layout.floatingPanelResizeEdge, dy: Layout.floatingPanelResizeEdge)
        guard inner.contains(content.convert(event.locationInWindow, from: nil)) else { return false }
        return !(frameView.hitTest(frameView.convert(event.locationInWindow, from: nil)) is NSScroller)
    }

    private func textNeeds(contentHeight: CGFloat) {
        // Resizing the window inside the layout pass that measured it would re-enter that pass.
        Task { [weak self] in self?.grow(toContentHeight: contentHeight) }
    }

    /// Taller for longer text, up to a share of the screen; the top edge stays.
    private func grow(toContentHeight contentHeight: CGFloat) {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let needed = frameRect(forContentRect: NSRect(x: 0, y: 0, width: frame.width, height: contentHeight)).height
        let height = FloatingPanelGeometry.grownHeight(current: frame.height, needed: needed,
                                                       limit: visible.height * Layout.floatingPanelMaxScreenShare)
        guard height != frame.height else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
    }
}

/// The question in one grey line, then the words to say; what does not fit scrolls.
private struct FloatingLines: View {
    let recording: RecordingController
    /// The height the content needs without scrolling, each time it changes.
    let onNeededHeight: (CGFloat) -> Void

    var body: some View {
        lines(scrolling: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(alignment: .top) {
                lines(scrolling: false)
                    .fixedSize(horizontal: false, vertical: true)
                    .hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onNeededHeight($0) }
            }
    }

    private func lines(scrolling: Bool) -> some View {
        VStack(alignment: .leading, spacing: Layout.spacing) {
            if let model = recording.active {
                let lines = model.floatingLines
                Text(lines.question ?? String(localized: "No question yet")).lineLimit(1).foregroundStyle(.secondary)
                if scrolling {
                    ScrollView { spoken(lines.answer) }
                } else {
                    spoken(lines.answer)
                }
                if !model.isRecording {
                    Text("Not recording").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Not recording").foregroundStyle(.secondary)
            }
        }
        .padding(Layout.cardPadding)
    }

    private func spoken(_ text: String?) -> some View {
        Text(text ?? "—").font(.title3).frame(maxWidth: .infinity, alignment: .leading)
    }
}
