import Testing
@testable import ZmistCore

struct HotkeyTableTests {
    @Test func combosReadInTheOrderMacOSPrintsModifiers() {
        #expect(KeyCombo([.shift, .command], "j").displayText == "⇧⌘J")
        #expect(KeyCombo([.option, .control], "A").displayText == "⌃⌥A")
    }

    @Test func noDefaultKeyMutesTeamsOrZoom() {
        let avoided: Set<KeyCombo> = [KeyCombo([.command, .shift], "M"), KeyCombo([.command, .shift], "A")]
        for action in HotkeyAction.allCases {
            for combo in HotkeyTable.combos(for: action, hands: .both) {
                #expect(!avoided.contains(combo), "\(action) uses \(combo.displayText)")
            }
        }
    }

    @Test func rightHandOnlyLeavesTheFloatingPanelWithoutAKey() {
        #expect(HotkeyTable.combos(for: .floatingPanel, hands: .right).isEmpty)
        #expect(HotkeyTable.combos(for: .floatingPanel, hands: .both) == [KeyCombo([.control, .option], "F")])
    }

    @Test func everyKeyOfEveryActionHasAKeyCode() {
        for hands in HotkeyHands.allCases {
            for action in HotkeyAction.allCases {
                for combo in HotkeyTable.combos(for: action, hands: hands) {
                    #expect(HotkeyKeyCodes.code(for: combo.key) != nil, "\(combo.displayText) would never be registered")
                }
            }
        }
    }

    @Test func noTwoLettersShareAKeyCode() {
        #expect(Set(HotkeyKeyCodes.codes.values).count == HotkeyKeyCodes.codes.count)
    }
}
