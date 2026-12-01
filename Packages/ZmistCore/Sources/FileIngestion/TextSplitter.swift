import Foundation

/// Cuts text without pages into ~600-token parts that never cross a section
/// (1.0 spec §3.3 step 3). Paragraphs stay whole unless one alone is too long.
enum TextSplitter {
    struct Section {
        let title: String
        let paragraphs: [String]
    }

    static func pages(from sections: [Section], firstNumber: Int = 1) -> [ExtractedPage] {
        let limit = Budgets.textPartTokens * Budgets.splitCharactersPerToken
        var pages: [ExtractedPage] = []
        for section in sections {
            var current: [String] = []
            var size = 0
            func flush() {
                let text = current.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { pages.append(ExtractedPage(number: firstNumber + pages.count, section: section.title, text: text)) }
                current.removeAll()
                size = 0
            }
            for paragraph in section.paragraphs.flatMap({ split(longParagraph: $0, limit: limit) }) {
                if size + paragraph.count > limit, !current.isEmpty { flush() }
                current.append(paragraph)
                size += paragraph.count
            }
            flush()
        }
        return pages
    }

    /// A paragraph longer than a part is cut at sentence ends, then at spaces.
    static func split(longParagraph: String, limit: Int) -> [String] {
        guard longParagraph.count > limit else { return [longParagraph] }
        var parts: [String] = []
        var rest = Substring(longParagraph)
        while rest.count > limit {
            let window = rest.prefix(limit)
            let cut = window.lastIndex(where: { ".!?\n".contains($0) }).map { rest.index(after: $0) }
                ?? window.lastIndex(of: " ")
                ?? window.endIndex
            parts.append(String(rest[..<cut]).trimmingCharacters(in: .whitespaces))
            rest = rest[cut...]
        }
        if !rest.trimmingCharacters(in: .whitespaces).isEmpty { parts.append(String(rest).trimmingCharacters(in: .whitespaces)) }
        return parts
    }

    /// Paragraphs of plain text: blank lines separate them.
    static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

/// TXT, code and pasted text: one untitled section.
struct PlainTextExtractor: PageExtractor {
    func extractPages(from url: URL) throws -> [ExtractedPage] {
        Self.pages(from: try TextFile.read(url))
    }

    static func pages(from text: String) -> [ExtractedPage] {
        TextSplitter.pages(from: [.init(title: "", paragraphs: TextSplitter.paragraphs(text))])
    }
}

/// Markdown: every `#` heading starts a section.
struct MarkdownExtractor: PageExtractor {
    func extractPages(from url: URL) throws -> [ExtractedPage] {
        Self.pages(from: try TextFile.read(url))
    }

    static func pages(from text: String) -> [ExtractedPage] {
        var sections: [TextSplitter.Section] = []
        var title = ""
        var body: [String] = []
        func close() {
            let paragraphs = TextSplitter.paragraphs(body.joined(separator: "\n"))
            if !paragraphs.isEmpty { sections.append(.init(title: title, paragraphs: paragraphs)) }
            body.removeAll()
        }
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("#") {
                close()
                title = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            } else {
                body.append(line)
            }
        }
        close()
        return TextSplitter.pages(from: sections)
    }
}

/// CSV: a page per 200 rows, the first 2,000 rows (1.0 spec §3.8).
struct CSVExtractor: PageExtractor {
    func extractPages(from url: URL) throws -> [ExtractedPage] {
        Self.pages(from: try TextFile.read(url))
    }

    static func pages(from text: String) -> [ExtractedPage] {
        let rows = parse(text).prefix(Budgets.tableMaxRows)
        guard let header = rows.first else { return [] }
        let body = Array(rows.dropFirst())
        return stride(from: 0, to: max(body.count, 1), by: Budgets.tableRowsPerPage).enumerated().map { index, start in
            let slice = body[start..<min(start + Budgets.tableRowsPerPage, body.count)]
            let lines = [header] + slice
            return ExtractedPage(number: index + 1, section: "rows \(start + 1)–\(start + slice.count)",
                                 text: lines.map { $0.joined(separator: " | ") }.joined(separator: "\n"))
        }
    }

    /// RFC 4180: quoted fields may hold commas, quotes ("") and line breaks.
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = Array(text).makeIterator()
        var pending: Character? = iterator.next()
        while let character = pending {
            pending = iterator.next()
            if quoted {
                if character == "\"" {
                    if pending == "\"" { field.append("\""); pending = iterator.next() } else { quoted = false }
                } else {
                    field.append(character)
                }
                continue
            }
            switch character {
            case "\"": quoted = true
            case ",", ";": row.append(field); field = ""
            case "\n", "\r\n", "\r":
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            default: field.append(character)
            }
        }
        row.append(field)
        if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
        return rows
    }
}

enum TextFile {
    static func read(_ url: URL) throws -> String {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw IngestionError.unreadable(error.localizedDescription)
        }
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .windowsCP1251) { return text }
        throw IngestionError.unreadable("The text is not UTF-8 or Windows-1251.")
    }
}
