import Foundation

/// Original pages for the detailed model (1.0 spec §4.3 step 3): the chosen
/// pages, the next page when the text stops mid-sentence or mid-table, up
/// to the token ceiling, visual pages with their image.
enum PageAssembler {
    struct Candidate: Sendable {
        let page: Page
        let fileName: String
    }

    struct Assembled: Sendable, Equatable {
        let blocks: [ContentBlock]
        let tags: [PageTag]
    }

    static func assemble(order: [PageTag], pages: [PageTag: Candidate], wider: Bool) -> Assembled {
        let maxPages = wider ? Budgets.widerMaxPages : Budgets.selectionMaxPages + Budgets.safetyNetSearchPages + Budgets.neighborPagesAllowance
        let ceiling = wider ? Budgets.detailedPagesTokenCeiling * 2 : Budgets.detailedPagesTokenCeiling
        var chosen: [PageTag] = []
        var used = 0
        func take(_ tag: PageTag) -> Bool {
            guard !chosen.contains(tag), chosen.count < maxPages, let candidate = pages[tag] else { return false }
            let weight = weight(of: candidate)
            guard used + weight <= ceiling || chosen.isEmpty else { return false }
            chosen.append(tag)
            used += weight
            return true
        }
        for tag in order where take(tag) {
            if let candidate = pages[tag], endsMidway(candidate.page.text) {
                _ = take(PageTag(fileId: tag.fileId, pageNumber: tag.pageNumber + 1))
            }
        }
        let blocks = chosen.compactMap { tag -> ContentBlock? in
            guard let candidate = pages[tag] else { return nil }
            return .searchResult(source: source(tag), title: "\(candidate.fileName), p. \(tag.pageNumber)",
                                 text: IngestionPipeline.readableText(candidate.page).isEmpty ? "(picture only)" : IngestionPipeline.readableText(candidate.page),
                                 weight: candidate.page.weightTokens.map(TokenWeight.counted) ?? .estimated)
        }
        return Assembled(blocks: blocks, tags: chosen)
    }

    /// Images are read only for the pages chosen, so a visual page is
    /// weighed as its largest possible render.
    static func weight(of candidate: Candidate) -> Int {
        let text = candidate.page.weightTokens ?? IngestionPipeline.readableText(candidate.page).count / Budgets.conservativeCharactersPerToken
        let image = candidate.page.isVisual ? Budgets.imageLongSidePixels * Budgets.imageLongSidePixels / Budgets.imagePixelsPerToken : 0
        return text + image
    }

    /// Text that stops without a sentence end, or inside a table row.
    static func endsMidway(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return false }
        if trimmed.components(separatedBy: "\n").last?.contains("|") == true { return true }
        return !".!?…»\")".contains(last)
    }

    static func source(_ tag: PageTag) -> String { "zmist://f\(tag.fileId)/\(tag.pageNumber)" }

    /// `zmist://f1/15` back to a tag, for citations.
    static func tag(fromSource source: String) -> PageTag? {
        PageTagParser.parseList(source.replacingOccurrences(of: "zmist://", with: "").replacingOccurrences(of: "/", with: ":")).first
    }
}
