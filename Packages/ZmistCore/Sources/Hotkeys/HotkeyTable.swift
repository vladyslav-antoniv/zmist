/// A key with modifiers, as shown and as registered.
public struct KeyCombo: Hashable, Sendable, Codable {
    public enum Modifier: String, Hashable, Sendable, Codable, CaseIterable, Comparable {
        case control, option, shift, command

        var symbol: String {
            switch self {
            case .control: "⌃"
            case .option: "⌥"
            case .shift: "⇧"
            case .command: "⌘"
            }
        }

        private var printOrder: Int {
            switch self {
            case .control: 0
            case .option: 1
            case .shift: 2
            case .command: 3
            }
        }

        public static func < (lhs: Modifier, rhs: Modifier) -> Bool {
            lhs.printOrder < rhs.printOrder
        }
    }

    /// The key's character, upper-case: "M", "J".
    public let key: String
    public let modifiers: Set<Modifier>

    public init(_ modifiers: Set<Modifier>, _ key: String) {
        self.key = key.uppercased()
        self.modifiers = modifiers
    }

    /// `⌘⇧J` is written `⇧⌘J` by macOS; the order is fixed so two equal
    /// combos always read the same.
    public var displayText: String {
        modifiers.sorted().map(\.symbol).joined() + key
    }
}

public enum HotkeyAction: String, Sendable, CaseIterable, Codable {
    case quickAnswer, detailedAnswer, fullScreenshot, regionScreenshot, floatingPanel, summary
}

/// Which hand's keys are active (screen 17 «Settings»).
public enum HotkeyHands: String, Sendable, CaseIterable, Codable {
    case both, right, left
}

/// The default keys: one modifier and one letter for what is pressed during a
/// call, with the letters next to each other so "screenshot, then detailed"
/// is two neighbouring keys.
///
/// ```
///  right hand, ⌘ under the thumb:   J detailed   K screenshot   M quick
///  left hand,  ⌥ under the thumb:   S quick      D screenshot   F detailed
/// ```
///
/// The left hand uses ⌥, not ⌘: ⌘S, ⌘D, ⌘F and ⌘X are Save, Find and Cut in
/// every app, and `HotkeyConflicts` refuses them.
public enum HotkeyTable {
    public static func rightHand(_ action: HotkeyAction) -> KeyCombo? {
        switch action {
        case .quickAnswer: KeyCombo([.command], "M")
        case .detailedAnswer: KeyCombo([.command], "J")
        case .fullScreenshot: KeyCombo([.command], "K")
        case .regionScreenshot: KeyCombo([.command, .shift], "K")
        case .floatingPanel, .summary: nil
        }
    }

    public static func leftHand(_ action: HotkeyAction) -> KeyCombo? {
        switch action {
        case .quickAnswer: KeyCombo([.option], "S")
        case .detailedAnswer: KeyCombo([.option], "F")
        case .fullScreenshot: KeyCombo([.option], "D")
        case .regionScreenshot: KeyCombo([.option, .shift], "D")
        case .floatingPanel: KeyCombo([.control, .option], "F")
        case .summary: KeyCombo([.control, .option], "E")
        }
    }

    /// What Settings and the window's buttons show: "⌘M · ⌥S"; empty when the action has no key.
    public static func keysText(for action: HotkeyAction, hands: HotkeyHands) -> String {
        combos(for: action, hands: hands).map(\.displayText).joined(separator: " · ")
    }

    /// The keys active for an action under a hands setting, right hand first.
    public static func combos(for action: HotkeyAction, hands: HotkeyHands) -> [KeyCombo] {
        switch hands {
        case .both: [rightHand(action), leftHand(action)].compactMap { $0 }
        case .right: [rightHand(action)].compactMap { $0 }
        case .left: [leftHand(action)].compactMap { $0 }
        }
    }
}
