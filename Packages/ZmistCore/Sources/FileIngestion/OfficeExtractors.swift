import Foundation
import ZIPFoundation

/// Reads the XML parts of an Office file. Office files are ZIP archives.
struct OfficeArchive {
    private let archive: Archive

    init(url: URL) throws {
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw IngestionError.unreadable("Not a valid Office file: \(error.localizedDescription)")
        }
    }

    var paths: [String] { archive.map(\.path) }

    func data(_ path: String) throws -> Data? {
        guard let entry = archive[path] else { return nil }
        var data = Data()
        do {
            _ = try archive.extract(entry, skipCRC32: false) { data.append($0) }
        } catch {
            throw IngestionError.unreadable("Could not read \(path): \(error.localizedDescription)")
        }
        return data
    }

    /// `Target` values of a part's relationships of one kind (`/image`, `/notesSlide`).
    func relationshipTargets(of part: String, kind: String) throws -> [String] {
        let folder = (part as NSString).deletingLastPathComponent
        let rels = folder + "/_rels/" + (part as NSString).lastPathComponent + ".rels"
        guard let data = try data(rels) else { return [] }
        let collector = ElementCollector(element: "Relationship")
        collector.parse(data)
        return collector.attributes.filter { ($0["Type"] ?? "").hasSuffix(kind) }.compactMap { $0["Target"] }.map { target in
            Self.resolve(target, from: folder)
        }
    }

    /// `ppt/slides` + `../media/a.png` → `ppt/media/a.png`.
    static func resolve(_ target: String, from folder: String) -> String {
        var parts = target.hasPrefix("/") ? [] : folder.split(separator: "/").map(String.init)
        for part in target.split(separator: "/").map(String.init) {
            if part == ".." { _ = parts.popLast() } else if part != "." { parts.append(part) }
        }
        return parts.joined(separator: "/")
    }
}

/// Element names without their namespace prefix: `x:row` and `row` are the
/// same element, and writers differ in which they use.
enum XMLName {
    static func local(_ name: String) -> String {
        name.split(separator: ":").last.map(String.init) ?? name
    }
}

/// Collects the attributes of every element with one name.
final class ElementCollector: NSObject, XMLParserDelegate {
    private let element: String
    private(set) var attributes: [[String: String]] = []

    init(element: String) { self.element = element }

    func parse(_ data: Data) {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if XMLName.local(name) == element { self.attributes.append(attributes) }
    }
}

/// DOCX: paragraphs, headings as sections, tables as rows (1.0 spec §3.8).
/// Embedded pictures become visual pages after the text.
struct DOCXExtractor: PageExtractor {
    func extract(from url: URL) throws -> Extraction {
        let archive = try OfficeArchive(url: url)
        guard let xml = try archive.data("word/document.xml") else { throw IngestionError.unreadable("No word/document.xml.") }
        let reader = DocumentReader()
        reader.parse(xml)
        var pages = TextSplitter.pages(from: reader.sections)
        for path in archive.paths.filter({ $0.hasPrefix("word/media/") }).sorted() {
            guard let data = try archive.data(path), let image = try? ImageEncoding.jpeg(ImageEncoding.cgImage(from: data)) else { continue }
            pages.append(ExtractedPage(number: pages.count + 1, section: "", text: "", image: image))
        }
        return Extraction(pages: pages)
    }

    final class DocumentReader: NSObject, XMLParserDelegate {
        private(set) var sections: [TextSplitter.Section] = []
        private var title = ""
        private var paragraphs: [String] = []
        private var paragraph = ""
        private var isHeading = false
        private var inText = false
        private var tableDepth = 0
        private var row: [String] = []
        private var cell = ""

        func parse(_ data: Data) {
            let parser = XMLParser(data: data)
            parser.delegate = self
            parser.parse()
            closeSection()
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            switch name {
            case "w:p": paragraph = ""; isHeading = false
            case "w:pStyle":
                let style = (attributes["w:val"] ?? "").lowercased()
                isHeading = style.hasPrefix("heading") || style == "title" || style.hasPrefix("заголовок")
            case "w:t": inText = true
            case "w:tab": paragraph += "\t"
            case "w:br": paragraph += "\n"
            case "w:tbl": tableDepth += 1
            case "w:tr": row = []
            case "w:tc": cell = ""
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inText { paragraph += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "w:t": inText = false
            case "w:p":
                let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
                if tableDepth > 0 {
                    cell += cell.isEmpty ? text : " " + text
                } else if isHeading, !text.isEmpty {
                    closeSection()
                    title = text
                } else if !text.isEmpty {
                    paragraphs.append(text)
                }
            case "w:tc": row.append(cell)
            case "w:tr": paragraphs.append(row.joined(separator: " | "))
            case "w:tbl": tableDepth -= 1
            default: break
            }
        }

        private func closeSection() {
            if !paragraphs.isEmpty { sections.append(.init(title: title, paragraphs: paragraphs)) }
            paragraphs.removeAll()
        }
    }
}

/// PPTX: one page per slide — its text, its speaker notes, its first
/// picture. Slides are not rendered (1.0 spec §3.8).
struct PPTXExtractor: PageExtractor {
    func extract(from url: URL) throws -> Extraction {
        let archive = try OfficeArchive(url: url)
        let slides = archive.paths
            .compactMap { path -> (Int, String)? in
                guard path.hasPrefix("ppt/slides/slide"), path.hasSuffix(".xml"),
                      let number = Int(path.dropFirst("ppt/slides/slide".count).dropLast(4)) else { return nil }
                return (number, path)
            }
            .sorted { $0.0 < $1.0 }
        return Extraction(pages: try slides.enumerated().map { index, slide in
            var text = try Self.text(archive.data(slide.1))
            if let notesPath = try archive.relationshipTargets(of: slide.1, kind: "/notesSlide").first {
                let notes = try Self.text(archive.data(notesPath)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !notes.isEmpty { text += "\n\nSpeaker notes: " + notes }
            }
            var image: EncodedImage?
            if let picture = try archive.relationshipTargets(of: slide.1, kind: "/image").first, let data = try archive.data(picture) {
                image = try? ImageEncoding.jpeg(ImageEncoding.cgImage(from: data))
            }
            return ExtractedPage(number: index + 1, section: "", text: text.trimmingCharacters(in: .whitespacesAndNewlines), image: image)
        })
    }

    /// The `a:t` runs of a slide, one line per `a:p` paragraph.
    static func text(_ data: Data?) -> String {
        guard let data else { return "" }
        let reader = DrawingTextReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    final class DrawingTextReader: NSObject, XMLParserDelegate {
        private(set) var lines: [String] = []
        private var line = ""
        private var inText = false

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            if name == "a:t" { inText = true }
            if name == "a:p" { line = "" }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inText { line += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "a:t" { inText = false }
            if name == "a:p" { lines.append(line.trimmingCharacters(in: .whitespaces)) }
        }
    }
}

/// Picks the reader for a file by its extension (1.0 spec §3.8).
enum FormatRegistry {
    static func format(of url: URL) throws -> MaterialFormat {
        switch url.pathExtension.lowercased() {
        case "pdf": return .pdf
        case "docx": return .docx
        case "pptx": return .pptx
        case "txt", "text", "swift", "py", "js", "ts", "java", "kt", "c", "h", "cpp", "json", "yaml", "yml", "html", "css": return .txt
        case "md", "markdown": return .markdown
        case "csv": return .csv
        case "jpg", "jpeg", "png", "heic": return .image
        case "mp4", "mov", "m4v", "avi", "mkv": throw IngestionError.unsupportedFormat("Video is not supported. Add the slides or a transcript instead.")
        case "mp3", "m4a", "wav", "aac", "flac": throw IngestionError.unsupportedFormat("Audio is not supported. Add a transcript instead.")
        case "zip", "rar", "7z", "tar", "gz": throw IngestionError.unsupportedFormat("Archives are not supported. Unpack them and add the files.")
        case "key", "pages", "numbers": throw IngestionError.unsupportedFormat("Keynote, Pages and Numbers files are not supported. Export to PDF first.")
        case "xlsx": return .xlsx
        case "doc", "ppt": throw IngestionError.unsupportedFormat("Old Office formats are not supported. Save as DOCX or PPTX, or export to PDF.")
        default: throw IngestionError.unsupportedFormat("This file type is not supported. Export it to PDF or plain text.")
        }
    }

    static func extractor(for format: MaterialFormat) throws -> any PageExtractor {
        switch format {
        case .pdf: PDFExtractor()
        case .docx: DOCXExtractor()
        case .pptx: PPTXExtractor()
        case .txt, .pastedText: PlainTextExtractor()
        case .markdown: MarkdownExtractor()
        case .csv: CSVExtractor()
        case .image: ImageExtractor()
        case .xlsx: XLSXExtractor()
        }
    }
}
