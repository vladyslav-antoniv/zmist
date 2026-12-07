import Carbon.HIToolbox

/// The virtual key code of each letter `HotkeyTable` uses. A letter missing
/// here is a key that is never registered and does nothing when pressed.
public enum HotkeyKeyCodes {
    public static func code(for key: String) -> Int? {
        codes[key]
    }

    static let codes: [String: Int] = [
        "A": kVK_ANSI_A, "D": kVK_ANSI_D, "E": kVK_ANSI_E, "F": kVK_ANSI_F, "J": kVK_ANSI_J,
        "K": kVK_ANSI_K, "L": kVK_ANSI_L, "M": kVK_ANSI_M, "S": kVK_ANSI_S, "X": kVK_ANSI_X,
    ]
}
