/// Cuts a page into ~400-token chunks that never leave the page; each
/// starts with `[file · section · p. N]` (1.0 spec §3.7).
enum Chunker {
    static func chunks(of page: Page, fileName: String) -> [(header: String, text: String)] {
        let header = "[" + [fileName, page.section, "p. \(page.number)"].filter { !$0.isEmpty }.joined(separator: " · ") + "]"
        let searchable = [page.text, page.description ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        guard !searchable.isEmpty else { return [] }
        let limit = Budgets.chunkTokens * Budgets.splitCharactersPerToken
        return TextSplitter.split(longParagraph: searchable, limit: limit).map { (header, $0) }
    }
}
