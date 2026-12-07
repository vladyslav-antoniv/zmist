import Foundation
@testable import ZmistCore

/// Workbooks written by hand as Excel lays them out: a workbook, its
/// relationships, shared strings and one XML part per sheet.
extension FixtureFactory {
    enum Cell {
        case shared(String), inline(String), number(String), bool(Bool), formula(String, result: String), error(String)
    }

    struct Sheet {
        var name: String
        /// Each row lists (column letters, cell); missing columns are empty cells.
        var rows: [[(String, Cell)]]
    }

    /// `prefix` writes every element as `x:row`, as some generators do.
    static func xlsx(_ sheets: [Sheet], prefix: String = "", in folder: URL, name: String = "budget.xlsx") throws -> URL {
        let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let p = prefix.isEmpty ? "" : prefix + ":"
        let ns = prefix.isEmpty ? "xmlns=\"\(main)\"" : "xmlns:\(prefix)=\"\(main)\""
        var shared: [String] = []
        func sharedIndex(_ text: String) -> Int {
            if let index = shared.firstIndex(of: text) { return index }
            shared.append(text)
            return shared.count - 1
        }
        var entries: [String: Data] = ["[Content_Types].xml": Data("<Types/>".utf8)]
        var sheetElements = ""
        var relationships = ""
        for (index, sheet) in sheets.enumerated() {
            let number = index + 1
            var rowsXML = ""
            for (rowIndex, row) in sheet.rows.enumerated() {
                var cells = ""
                for (column, cell) in row {
                    let reference = "\(column)\(rowIndex + 1)"
                    switch cell {
                    case .shared(let text): cells += "<\(p)c r=\"\(reference)\" t=\"s\"><\(p)v>\(sharedIndex(text))</\(p)v></\(p)c>"
                    case .inline(let text): cells += "<\(p)c r=\"\(reference)\" t=\"inlineStr\"><\(p)is><\(p)t>\(escape(text))</\(p)t></\(p)is></\(p)c>"
                    case .number(let value): cells += "<\(p)c r=\"\(reference)\"><\(p)v>\(value)</\(p)v></\(p)c>"
                    case .bool(let value): cells += "<\(p)c r=\"\(reference)\" t=\"b\"><\(p)v>\(value ? 1 : 0)</\(p)v></\(p)c>"
                    case .formula(let formula, let result): cells += "<\(p)c r=\"\(reference)\"><\(p)f>\(formula)</\(p)f><\(p)v>\(result)</\(p)v></\(p)c>"
                    case .error(let code): cells += "<\(p)c r=\"\(reference)\" t=\"e\"><\(p)v>\(code)</\(p)v></\(p)c>"
                    }
                }
                rowsXML += "<\(p)row r=\"\(rowIndex + 1)\">\(cells)</\(p)row>"
            }
            entries["xl/worksheets/sheet\(number).xml"] = Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><\(p)worksheet \(ns)><\(p)sheetData>\(rowsXML)</\(p)sheetData></\(p)worksheet>".utf8)
            sheetElements += "<\(p)sheet name=\"\(escape(sheet.name))\" sheetId=\"\(number)\" r:id=\"rId\(number)\"/>"
            relationships += "<Relationship Id=\"rId\(number)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(number).xml\"/>"
        }
        let rNamespace = "xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\""
        entries["xl/workbook.xml"] = Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><\(p)workbook \(ns) \(rNamespace)><\(p)sheets>\(sheetElements)</\(p)sheets></\(p)workbook>".utf8)
        entries["xl/_rels/workbook.xml.rels"] = Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\(relationships)</Relationships>".utf8)
        let items = shared.map { "<\(p)si><\(p)t>\(escape($0))</\(p)t></\(p)si>" }.joined()
        entries["xl/sharedStrings.xml"] = Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><\(p)sst \(ns) count=\"\(shared.count)\">\(items)</\(p)sst>".utf8)
        return try zip(entries, in: folder, name: name)
    }

    /// A sheet with a header and `count` numbered rows of readings.
    static func readings(_ name: String, count: Int) -> Sheet {
        Sheet(name: name, rows: [[("A", .shared("№")), ("B", .shared("Напруга, В"))]]
            + (1...count).map { [("A", .number("\($0)")), ("B", .number("3.\($0 % 10)"))] })
    }
}
