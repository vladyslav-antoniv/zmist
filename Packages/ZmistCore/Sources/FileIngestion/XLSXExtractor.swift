import Foundation

/// XLSX: every sheet as a table (1.0 spec §3.8). Reads shared strings,
/// inline strings, numbers, booleans and the last value of formulas.
/// Styles are not read, so dates stay Excel serial numbers.
struct XLSXExtractor: PageExtractor {
    func extract(from url: URL) throws -> Extraction {
        let archive = try OfficeArchive(url: url)
        let sharedStrings = try archive.data("xl/sharedStrings.xml").map(SharedStringsReader.strings) ?? []
        let tables = try sheets(in: archive).map { sheet -> TablePages.Table in
            guard let xml = try archive.data(sheet.path) else { throw IngestionError.unreadable("No \(sheet.path).") }
            return TablePages.Table(name: sheet.name, rows: try SheetReader.rows(xml, sharedStrings: sharedStrings))
        }
        return TablePages.extraction(of: tables)
    }

    /// Sheets in workbook order, with the part each one lives in.
    private func sheets(in archive: OfficeArchive) throws -> [(name: String, path: String)] {
        guard let workbook = try archive.data("xl/workbook.xml") else { throw IngestionError.unreadable("No xl/workbook.xml.") }
        let targets = try archive.data("xl/_rels/workbook.xml.rels").map { data -> [String: String] in
            let collector = ElementCollector(element: "Relationship")
            collector.parse(data)
            return Dictionary(collector.attributes.compactMap { attributes in
                attributes["Id"].flatMap { id in attributes["Target"].map { (id, OfficeArchive.resolve($0, from: "xl")) } }
            }, uniquingKeysWith: { first, _ in first })
        } ?? [:]
        let collector = ElementCollector(element: "sheet")
        collector.parse(workbook)
        return collector.attributes.compactMap { attributes in
            let relationship = attributes.first { XMLName.local($0.key) == "id" && $0.key.contains(":") }?.value
            guard let name = attributes["name"], let relationship, let path = targets[relationship] else { return nil }
            return (name, path)
        }
    }
}

/// `xl/sharedStrings.xml`: one string per `si`, its `t` runs joined.
/// Phonetic guides (`rPh`) are not part of the text.
final class SharedStringsReader: NSObject, XMLParserDelegate {
    private var strings: [String] = []
    private var current = ""
    private var inText = false
    private var phoneticDepth = 0

    static func strings(_ data: Data) -> [String] {
        let reader = SharedStringsReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        return reader.strings
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch XMLName.local(name) {
        case "si": current = ""
        case "rPh": phoneticDepth += 1
        case "t": inText = phoneticDepth == 0
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { current += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch XMLName.local(name) {
        case "si": strings.append(current)
        case "rPh": phoneticDepth -= 1
        case "t": inText = false
        default: break
        }
    }
}

/// One worksheet: its non-empty rows, each cell in the column its
/// reference (`C7`) names, so a skipped cell leaves an empty column.
final class SheetReader: NSObject, XMLParserDelegate {
    private let sharedStrings: [String]
    private var rows: [[String]] = []
    private var row: [Int: String] = [:]
    private var column = 0
    private var type = ""
    private var value = ""
    private var inValue = false
    private var failure: IngestionError?

    private init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    static func rows(_ data: Data, sharedStrings: [String]) throws -> [[String]] {
        let reader = SheetReader(sharedStrings: sharedStrings)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.parse()
        if let failure = reader.failure { throw failure }
        return reader.rows
    }

    /// `AB12` → 27 (zero-based column of the letters).
    static func columnIndex(of reference: String) -> Int? {
        let letters = reference.prefix { $0.isLetter }.uppercased()
        guard !letters.isEmpty else { return nil }
        return letters.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch XMLName.local(name) {
        case "row":
            row = [:]
            column = 0
        case "c":
            column = attributes["r"].flatMap(Self.columnIndex) ?? column
            type = attributes["t"] ?? "n"
            value = ""
        case "v", "t":
            inValue = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue { value += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch XMLName.local(name) {
        case "v", "t":
            inValue = false
        case "c":
            let text = cellText()
            if !text.isEmpty { row[column] = text }
            column += 1
        case "row":
            guard let last = row.keys.max() else { return }
            rows.append((0...last).map { row[$0] ?? "" })
        default:
            break
        }
    }

    private func cellText() -> String {
        switch type {
        case "s":
            guard let index = Int(value), sharedStrings.indices.contains(index) else {
                failure = .unreadable("A cell points at shared string \(value), which the file does not have.")
                return ""
            }
            return sharedStrings[index]
        case "b":
            return value == "1" ? "TRUE" : "FALSE"
        default:
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
