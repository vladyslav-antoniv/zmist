import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import ZmistCore

/// Registers the global keys of 1.0 spec §6.2 with KeyboardShortcuts and
/// routes them to the active conversation. Screenshot, floating panel and
/// summary keys arrive with their stages; until then they are not taken.
@MainActor
final class HotkeyRegistrar {
    private let recording: RecordingController
    private var registered: [KeyboardShortcuts.Name] = []
    private(set) var conflicts: [HotkeyConflicts.Conflict] = []

    init(recording: RecordingController) {
        self.recording = recording
    }

    func apply(hands: HotkeyHands) {
        registered.forEach { KeyboardShortcuts.disable($0) }
        registered.removeAll()
        let assignments = HotkeyConflicts.defaults(hands: hands)
        conflicts = HotkeyConflicts.find(in: assignments)
        guard conflicts.isEmpty else { return }
        for action in [HotkeyAction.quickAnswer, .detailedAnswer] {
            for (index, combo) in (assignments[action] ?? []).enumerated() {
                guard let shortcut = Self.shortcut(for: combo) else { continue }
                let name = KeyboardShortcuts.Name("\(action.rawValue)-\(index)", default: shortcut)
                KeyboardShortcuts.setShortcut(shortcut, for: name)
                KeyboardShortcuts.onKeyDown(for: name) { [weak self] in
                    self?.fire(action)
                }
                KeyboardShortcuts.enable(name)
                registered.append(name)
            }
        }
    }

    private func fire(_ action: HotkeyAction) {
        guard let model = recording.active else { return }
        let kind: AnswerKind = action == .quickAnswer ? .quick : .detailed
        Task { await model.askFromHotkey(kind) }
    }

    static func shortcut(for combo: KeyCombo) -> KeyboardShortcuts.Shortcut? {
        guard let code = keyCodes[combo.key] else { return nil }
        var modifiers: NSEvent.ModifierFlags = []
        if combo.modifiers.contains(.command) { modifiers.insert(.command) }
        if combo.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if combo.modifiers.contains(.option) { modifiers.insert(.option) }
        if combo.modifiers.contains(.control) { modifiers.insert(.control) }
        return KeyboardShortcuts.Shortcut(KeyboardShortcuts.Key(rawValue: code), modifiers: modifiers)
    }

    private static let keyCodes: [String: Int] = [
        "A": kVK_ANSI_A, "D": kVK_ANSI_D, "E": kVK_ANSI_E, "F": kVK_ANSI_F, "J": kVK_ANSI_J,
        "L": kVK_ANSI_L, "M": kVK_ANSI_M, "S": kVK_ANSI_S, "X": kVK_ANSI_X,
    ]
}
