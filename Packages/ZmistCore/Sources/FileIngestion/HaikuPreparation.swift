import Foundation

/// Descriptions and maps, the two paid steps of 1.0 spec §3.3. Each request
/// is written to `usage_log` against its file.
public struct HaikuPreparation: PageDescriber, MapWriter {
    private let provider: any AnswerProvider
    private let usage: any UsageRecorder

    public init(provider: any AnswerProvider, usage: any UsageRecorder) {
        self.provider = provider
        self.usage = usage
    }

    public func describe(page: ExtractedPage, image: EncodedImage, isScan: Bool, fileId: Int64) async throws -> String {
        let task = isScan ? PreparationPrompts.transcribe : PreparationPrompts.describe
        let request = ClaudeRequest(
            purpose: .pageDescription, model: .haiku, maxTokens: Budgets.descriptionMaxTokens, system: [],
            messages: [ClaudeMessage(role: .user, content: [
                .image(jpeg: image.jpeg, pixelWidth: image.pixelWidth, pixelHeight: image.pixelHeight),
                .text(page.text.isEmpty ? task : task + "\n\nText found on the page:\n" + page.text),
            ])]
        )
        return try await run(request, fileId: fileId)
    }

    public func writeMap(fileName: String, pages: [Page], fileId: Int64) async throws -> FileMap {
        var fileLine = ""
        var sections: [String] = []
        var pageLines: [String] = []
        for part in MapParts.split(pages) {
            let body = part.map { page in
                "⟦p. \(page.number)⟧" + (page.section.isEmpty ? "" : " [\(page.section)]") + "\n" + [page.text, page.description ?? ""].joined(separator: "\n")
            }.joined(separator: "\n\n")
            let request = ClaudeRequest(
                purpose: .fileMap, model: .haiku, maxTokens: Budgets.mapMaxTokens(pages: part.count), system: [.text(PreparationPrompts.map)],
                messages: [ClaudeMessage(role: .user, content: [.text("File: \(fileName), \(pages.count) pages.\n\n" + body)])]
            )
            let parsed = MapParts.parse(try await run(request, fileId: fileId))
            if fileLine.isEmpty { fileLine = parsed.file }
            sections += parsed.sections
            pageLines += parsed.pages
        }
        return FileMap(fileId: fileId, fileLine: fileLine, sectionLines: sections.joined(separator: "\n"), pageLines: pageLines.joined(separator: "\n"))
    }

    private func run(_ request: ClaudeRequest, fileId: Int64) async throws -> String {
        let started = Date()
        let result = try await BackgroundRequest.collect(request, provider: provider)
        try await usage.recordUsage(UsageEntry(
            fileId: fileId, step: request.purpose.usageStep, model: request.model.rawValue, usage: result.usage, startedAt: started,
            durationMilliseconds: Int64(Date().timeIntervalSince(started) * 1_000), price: Pricing.price(of: result.usage, model: request.model)
        ))
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum MapParts {
    /// Parts of at most `mapPartMaxTokens`, by counted page weights.
    static func split(_ pages: [Page]) -> [[Page]] {
        var parts: [[Page]] = []
        var current: [Page] = []
        var size = 0
        for page in pages {
            let weight = page.weightTokens ?? (page.text.count / Budgets.conservativeCharactersPerToken)
            if size + weight > Budgets.mapPartMaxTokens, !current.isEmpty {
                parts.append(current)
                current = []
                size = 0
            }
            current.append(page)
            size += weight
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    /// `FILE: …`, `SECTION: p. 10–15 · …`, `PAGE: p. 13 · …`; other lines are ignored.
    static func parse(_ text: String) -> (file: String, sections: [String], pages: [String]) {
        var file = ""
        var sections: [String] = []
        var pages: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("FILE:") { file = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
            else if trimmed.hasPrefix("SECTION:") { sections.append(String(trimmed.dropFirst(8)).trimmingCharacters(in: .whitespaces)) }
            else if trimmed.hasPrefix("PAGE:") { pages.append(String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)) }
        }
        return (file, sections, pages)
    }
}

enum PreparationPrompts {
    static let describe = """
    This is one page of the user's file. In 2–5 sentences, say what the picture shows: \
    the kind of picture, what is labeled, the numbers and relations that matter. Write \
    in the language of the page. Write only the description.
    """
    static let transcribe = """
    This is a scanned page. Transcribe all of its text verbatim, keeping line breaks and \
    tables as text. Then, if there is a picture, add one line starting with "Picture:" \
    that says what it shows. Write nothing else.
    """
    static let map = """
    Write a map of the file below so another model can find pages in it. Use exactly \
    these line forms and nothing else:
    FILE: <what the file is, one line, with the page count>
    SECTION: p. <first>–<last> · <what this part covers>
    PAGE: p. <n> · <what is on the page, about 15 words>
    One SECTION line per part of the file, one PAGE line for every page given. Write in \
    the language of the file. Never answer questions about the file; only map it.
    """
}
