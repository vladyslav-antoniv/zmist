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

/// The default keys of 1.0 spec §6.2 «Hotkeys».
public enum HotkeyTable {
    public static func rightHand(_ action: HotkeyAction) -> KeyCombo? {
        switch action {
        case .quickAnswer: KeyCombo([.command], "M")
        case .detailedAnswer: KeyCombo([.command, .shift], "J")
        case .fullScreenshot: KeyCombo([.command, .shift], "L")
        case .regionScreenshot: KeyCombo([.option, .command], "L")
        case .floatingPanel, .summary: nil
        }
    }

    public static func leftHand(_ action: HotkeyAction) -> KeyCombo? {
        switch action {
        case .quickAnswer: KeyCombo([.control, .option], "A")
        case .detailedAnswer: KeyCombo([.control, .option], "D")
        case .fullScreenshot: KeyCombo([.control, .option], "S")
        case .regionScreenshot: KeyCombo([.control, .option], "X")
        case .floatingPanel: KeyCombo([.control, .option], "F")
        case .summary: KeyCombo([.control, .option], "E")
        }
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
