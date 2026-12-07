/// Checks a set of hotkeys before they are registered (1.0 spec §6.2).
public enum HotkeyConflicts {
    public enum Conflict: Sendable, Equatable {
        case usedTwice(KeyCombo, [HotkeyAction])
        /// ⌘⇧M and ⌘⇧A mute Microsoft Teams and Zoom.
        case mutesCallApp(KeyCombo, HotkeyAction)
        /// Taken by macOS or by every app: ⌘Q, ⌘W, ⌘Tab…
        case reservedBySystem(KeyCombo, HotkeyAction)
    }

    static let callAppMute: Set<KeyCombo> = [KeyCombo([.command, .shift], "M"), KeyCombo([.command, .shift], "A")]
    static let system: Set<KeyCombo> = Set(["Q", "W", "H", "C", "V", "X", "Z", "A", "S", "O", "N", "P", "F", ","].map { KeyCombo([.command], $0) })
        .union([KeyCombo([.command], "TAB"), KeyCombo([.command], "SPACE"), KeyCombo([.command, .shift], "3"), KeyCombo([.command, .shift], "4"), KeyCombo([.command, .shift], "5")])

    public static func find(in assignments: [HotkeyAction: [KeyCombo]]) -> [Conflict] {
        var conflicts: [Conflict] = []
        var owners: [KeyCombo: [HotkeyAction]] = [:]
        for action in HotkeyAction.allCases {
            for combo in assignments[action] ?? [] {
                owners[combo, default: []].append(action)
                if callAppMute.contains(combo) { conflicts.append(.mutesCallApp(combo, action)) }
                if system.contains(combo) { conflicts.append(.reservedBySystem(combo, action)) }
            }
        }
        for (combo, actions) in owners where actions.count > 1 {
            conflicts.append(.usedTwice(combo, actions))
        }
        return conflicts
    }

    public static func defaults(hands: HotkeyHands) -> [HotkeyAction: [KeyCombo]] {
        Dictionary(uniqueKeysWithValues: HotkeyAction.allCases.map { ($0, HotkeyTable.combos(for: $0, hands: hands)) })
    }
}
