import Foundation

/// Reads page tags the models write: `⟦f1:12⟧` at the end of a quick answer,
/// `f1:12,f1:15,f2:4` from page selection (1.0 spec §4.1, §4.2).
public enum PageTagParser {
    /// The answer without its bracketed tags, and the tags in order, once each.
    public static func splitAnswer(_ text: String) -> (text: String, tags: [PageTag]) {
        var tags: [PageTag] = []
        var clean = ""
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "⟦") {
            clean += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "⟧") else {
                rest = rest[open...]
                break
            }
            tags += parseList(String(rest[rest.index(after: open)..<close]))
            rest = rest[rest.index(after: close)...]
        }
        clean += rest
        return (clean.trimmingCharacters(in: .whitespacesAndNewlines), unique(tags))
    }

    /// The answer as it may be shown before it is saved clean (streaming,
    /// stopped or failed): finished tags dropped, a half-written one cut off.
    public static func visibleText(_ text: String) -> String {
        let clean = splitAnswer(text).text
        guard let open = clean.firstIndex(of: "⟦") else { return clean }
        return String(clean[..<open]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `f1:12, f1:15` → tags; anything else in the text is ignored.
    public static func parseList(_ text: String) -> [PageTag] {
        unique(text.matches(of: /f(\d+):(\d+)/).compactMap { match in
            guard let file = Int64(match.output.1), let page = Int(match.output.2) else { return nil }
            return PageTag(fileId: file, pageNumber: page)
        })
    }

    private static func unique(_ tags: [PageTag]) -> [PageTag] {
        var seen = Set<PageTag>()
        return tags.filter { seen.insert($0).inserted }
    }
}
