import Foundation
import Testing
@testable import ZmistCore

struct XLSXExtractorTests {
    private func extract(_ sheets: [FixtureFactory.Sheet], prefix: String = "") throws -> Extraction {
        try XLSXExtractor().extract(from: FixtureFactory.xlsx(sheets, prefix: prefix, in: FixtureFactory.folder()))
    }

    private let kinds = FixtureFactory.Sheet(name: "Бюджет", rows: [
        [("A", .shared("Деталь")), ("B", .shared("Ціна")), ("C", .shared("Є")), ("D", .shared("Разом"))],
        [("A", .inline("BME280")), ("B", .number("4.5")), ("C", .bool(true)), ("D", .formula("B2*2", result: "9"))],
        [("A", .shared("ESP32")), ("B", .error("#N/A")), ("C", .bool(false))],
    ])

    @Test func sharedInlineNumberBooleanFormulaAndErrorCellsAreRead() throws {
        let page = try #require(try extract([kinds]).pages.first)
        #expect(page.text == "Деталь | Ціна | Є | Разом\nBME280 | 4.5 | TRUE | 9\nESP32 | #N/A | FALSE")
    }

    @Test func aSkippedCellLeavesItsColumnEmpty() throws {
        let sheet = FixtureFactory.Sheet(name: "Аркуш1", rows: [
            [("A", .shared("Дата")), ("B", .shared("Датчик")), ("C", .shared("Значення"))],
            [("A", .number("45627")), ("C", .number("21"))],
        ])
        #expect(try extract([sheet]).pages[0].text.hasSuffix("\n45627 |  | 21"))
    }

    @Test func eachSheetStartsItsOwnPagesUnderItsNameAndHeader() throws {
        let pages = try extract([FixtureFactory.readings("Січень", count: 3), kinds]).pages
        #expect(pages.map(\.section) == ["Січень · rows 1–3", "Бюджет · rows 1–2"])
        #expect(pages.map(\.number) == [1, 2])
        #expect(pages[1].text.hasPrefix("Деталь | Ціна"))
    }

    @Test func aSheetOf450RowsIsThreePagesWithTheHeaderOnEach() throws {
        let pages = try extract([FixtureFactory.readings("Заміри", count: 450)]).pages
        #expect(pages.map(\.section) == ["Заміри · rows 1–200", "Заміри · rows 201–400", "Заміри · rows 401–450"])
        #expect(pages.allSatisfy { $0.text.hasPrefix("№ | Напруга, В\n") })
    }

    @Test func onlyTheFirst2000RowsOfTheFileAreReadAndTheTotalIsKept() throws {
        let extraction = try extract([FixtureFactory.readings("Перший", count: 1_499), FixtureFactory.readings("Другий", count: 1_499)])
        #expect(extraction.tableRowCount == 3_000)
        let rowsRead = extraction.pages.reduce(0) { $0 + $1.text.components(separatedBy: "\n").count - 1 }
        #expect(rowsRead == Budgets.tableMaxRows - 2)
        #expect(extraction.pages.last?.section == "Другий · rows 401–499")
    }

    @Test func elementsWithANamespacePrefixAreRead() throws {
        let page = try #require(try extract([kinds], prefix: "x").pages.first)
        #expect(page.text.hasPrefix("Деталь | Ціна | Є | Разом\nBME280 | 4.5"))
    }

    @Test func richTextJoinsItsRunsAndSkipsPhoneticGuides() {
        let xml = #"<sst><si><r><t>Мета</t></r><r><t>станція</t></r><rPh><t>ignored</t></rPh></si><si><t>STM32</t></si></sst>"#
        #expect(SharedStringsReader.strings(Data(xml.utf8)) == ["Метастанція", "STM32"])
    }

    @Test func aCellPointingPastTheSharedStringsIsAnErrorNotABlank() {
        let xml = #"<worksheet><sheetData><row><c r="A1" t="s"><v>7</v></c></row></sheetData></worksheet>"#
        #expect(throws: IngestionError.self) { try SheetReader.rows(Data(xml.utf8), sharedStrings: ["one"]) }
    }

    @Test func columnLettersBecomeZeroBasedIndexes() {
        #expect(SheetReader.columnIndex(of: "A1") == 0)
        #expect(SheetReader.columnIndex(of: "Z9") == 25)
        #expect(SheetReader.columnIndex(of: "AB12") == 27)
    }
}
