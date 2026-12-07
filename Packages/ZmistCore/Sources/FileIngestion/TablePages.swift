/// CSV and XLSX as pages (1.0 spec §3.8): each table starts its own pages,
/// a page holds 200 rows under the table's header, and only the first 2,000
/// rows of the file are read.
enum TablePages {
    /// A CSV file, or one sheet of a workbook.
    struct Table {
        let name: String?
        /// Non-empty rows; the first one is the header.
        let rows: [[String]]
    }

    static func extraction(of tables: [Table]) -> Extraction {
        var pages: [ExtractedPage] = []
        var rowsLeft = Budgets.tableMaxRows
        for table in tables where rowsLeft > 0 {
            let rows = Array(table.rows.prefix(rowsLeft))
            guard let header = rows.first else { continue }
            rowsLeft -= rows.count
            let body = Array(rows.dropFirst())
            for start in stride(from: 0, to: max(body.count, 1), by: Budgets.tableRowsPerPage) {
                let slice = body[start..<min(start + Budgets.tableRowsPerPage, body.count)]
                let lines = [header] + slice
                pages.append(ExtractedPage(number: pages.count + 1, section: section(table.name, from: start + 1, count: slice.count),
                                           text: lines.map { $0.joined(separator: " | ") }.joined(separator: "\n")))
            }
        }
        return Extraction(pages: pages, tableRowCount: tables.reduce(0) { $0 + $1.rows.count })
    }

    private static func section(_ name: String?, from first: Int, count: Int) -> String {
        let rows = count > 0 ? "rows \(first)–\(first + count - 1)" : ""
        return [name, rows].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
