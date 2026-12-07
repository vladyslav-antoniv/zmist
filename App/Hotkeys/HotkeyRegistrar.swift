import AppKit
import KeyboardShortcuts
import Observation
import ZmistCore

/// Registers the global keys of 1.0 spec §6.2 with KeyboardShortcuts and
/// routes them. The summary key works on a conversation that has ended.
/// Answer and screenshot keys are taken from other apps only while Zmist
/// records: ⌘M, ⌘J and ⌘K belong to those apps the rest of the time.
@MainActor
@Observable
final class HotkeyRegistrar {
    private static let callActions: Set<HotkeyAction> = [.quickAnswer, .detailedAnswer, .fullScreenshot, .regionScreenshot]

    private let recording: RecordingController
    private let screenshots: ScreenshotController
    private var registered: [KeyboardShortcuts.Name] = []
    private var callKeys: [KeyboardShortcuts.Name] = []
    private var callKeysActive = false
    private(set) var conflicts: [HotkeyConflicts.Conflict] = []
    private(set) var isApplied = false
    /// The hand setting the keys are registered for; the window's buttons show its keys.
    private(set) var hands: HotkeyHands = .both

    init(recording: RecordingController, screenshots: ScreenshotController) {
        self.recording = recording
        self.screenshots = screenshots
        followRecording()
    }

    /// Replaces the registered keys; called at launch and on every change in Settings.
    func apply(hands: HotkeyHands) {
        isApplied = true
        self.hands = hands
        // Removing the handler, not only the key: `onKeyDown` adds one more
        // on every call, and two handlers would send two answer requests.
        registered.forEach { KeyboardShortcuts.removeHandler(for: $0) }
        registered.removeAll()
        callKeys.removeAll()
        let assignments = HotkeyConflicts.defaults(hands: hands)
        conflicts = HotkeyConflicts.find(in: assignments)
        guard conflicts.isEmpty else { return }
        for action in [HotkeyAction.quickAnswer, .detailedAnswer, .fullScreenshot, .regionScreenshot, .floatingPanel, .summary] {
            for (index, combo) in (assignments[action] ?? []).enumerated() {
                guard let shortcut = Self.shortcut(for: combo) else { continue }
                let name = KeyboardShortcuts.Name("\(action.rawValue)-\(index)", default: shortcut)
                KeyboardShortcuts.setShortcut(shortcut, for: name)
                KeyboardShortcuts.onKeyDown(for: name) { [weak self] in
                    self?.fire(action)
                }
                registered.append(name)
                if Self.callActions.contains(action) { callKeys.append(name) }
            }
        }
        setCallKeys(active: callKeysActive)
    }

    private func followRecording() {
        let isRecording = withObservationTracking { recording.isRecording } onChange: { [weak self] in
            Task { @MainActor in self?.followRecording() }
        }
        setCallKeys(active: isRecording)
    }

    private func setCallKeys(active: Bool) {
        callKeysActive = active
        if active { KeyboardShortcuts.enable(callKeys) } else { KeyboardShortcuts.disable(callKeys) }
    }

    private func fire(_ action: HotkeyAction) {
        switch action {
        case .quickAnswer, .detailedAnswer:
            guard let model = recording.active else { return }
            let kind: AnswerKind = action == .quickAnswer ? .quick : .detailed
            Task { await model.askFromHotkey(kind) }
        case .fullScreenshot: screenshots.captureFullScreen()
        case .regionScreenshot: screenshots.captureRegion()
        case .floatingPanel: screenshots.toggleFloatingPanel()
        case .summary:
            guard let afterCall = recording.active?.afterCall, recording.active?.isRecording == false else { return }
            Task { await afterCall.writeSummary() }
        }
    }

    static func shortcut(for combo: KeyCombo) -> KeyboardShortcuts.Shortcut? {
        guard let code = HotkeyKeyCodes.code(for: combo.key) else { return nil }
        var modifiers: NSEvent.ModifierFlags = []
        if combo.modifiers.contains(.command) { modifiers.insert(.command) }
        if combo.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if combo.modifiers.contains(.option) { modifiers.insert(.option) }
        if combo.modifiers.contains(.control) { modifiers.insert(.control) }
        return KeyboardShortcuts.Shortcut(KeyboardShortcuts.Key(rawValue: code), modifiers: modifiers)
    }

}
