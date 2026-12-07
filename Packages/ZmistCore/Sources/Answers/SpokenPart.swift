import Foundation

/// An answer has two parts: what the materials say, with its sources, and the
/// same thing the way the user would say it out loud. The model writes the
/// second part after a line that starts with `marker`, sometimes in bold.
public enum SpokenPart {
    public static let marker = "SAY:"

    /// The answer split at the first line that starts with the marker.
    /// `spoken` is nil until the model has written it; a half-written marker
    /// at the end is not shown.
    public static func split(_ text: String) -> (main: String, spoken: String?) {
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let opening = markerOpening(in: line) else { continue }
            let spoken = spokenText(text[opening.end...], bold: opening.bold)
            return (mainText(text[..<line.startIndex]), spoken.isEmpty ? nil : spoken)
        }
        return (withoutHalfMarker(text), nil)
    }

    /// `SAY:` or `**SAY:` at the start of the line, after spaces.
    private static func markerOpening(in line: Substring) -> (end: String.Index, bold: Bool)? {
        var rest = line.drop { $0 == " " }
        let bold = rest.hasPrefix("**")
        if bold { rest = rest.dropFirst(2) }
        guard rest.hasPrefix(marker) else { return nil }
        return (rest.index(rest.startIndex, offsetBy: marker.count), bold)
    }

    private static func mainText(_ text: Substring) -> String {
        let main = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard main == "**" || main.hasSuffix("\n**") else { return main }
        return String(main.dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `**SAY:** words` and `**SAY: words**` both give `words`.
    private static func spokenText(_ text: Substring, bold: Bool) -> String {
        var spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if spoken.hasPrefix("**") {
            spoken.removeFirst(2)
        } else if bold, spoken.hasSuffix("**") {
            spoken.removeLast(2)
        }
        return spoken.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// While streaming, a last line that may still become the marker
    /// (`S`, `SA`, `**SA`) is held back.
    private static func withoutHalfMarker(_ text: String) -> String {
        guard let newline = text.lastIndex(of: "\n") else { return text }
        let tail = text[text.index(after: newline)...]
        var core = tail.drop { $0 == " " }
        let stars = core.prefix { $0 == "*" }.count
        guard stars <= 2 else { return text }
        core = core.dropFirst(stars)
        guard stars > 0 || !core.isEmpty, core.count < marker.count, marker.hasPrefix(core) else { return text }
        return text[..<newline].trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
