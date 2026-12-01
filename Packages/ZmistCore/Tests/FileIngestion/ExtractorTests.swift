import Foundation
import PDFKit
import Testing
@testable import ZmistCore

struct ExtractorTests {
    @Test func markdownHeadingsAreSectionsAndPartsNeverCrossThem() throws {
        let long = (0..<40).map { "Речення номер \($0) про живлення метеостанції від акумулятора." }.joined(separator: " ")
        let pages = MarkdownExtractor.pages(from: "# Вступ\nКоротко.\n\n# Живлення\n\(long)\n\n\(long)")
        #expect(pages.first?.section == "Вступ")
        #expect(pages.first?.text == "Коротко.")
        #expect(pages.dropFirst().allSatisfy { $0.section == "Живлення" })
        #expect(pages.count > 2)
        let limit = Budgets.textPartTokens * Budgets.splitCharactersPerToken
        #expect(pages.allSatisfy { $0.text.count <= limit })
        #expect(pages.map(\.number) == Array(1...pages.count))
    }

    @Test func docxHeadingsTablesAndParagraphs() throws {
        let folder = try FixtureFactory.folder()
        let url = try FixtureFactory.docx(sections: [("Вимоги", ["Поля 2 см.", "Шрифт 14."]), ("Оформлення", ["Таблиці з підписом."])],
                                          table: [["Параметр", "Значення"], ["Поля", "2 см"]], in: folder)
        let pages = try DOCXExtractor().extract(from: url).pages
        #expect(pages.map(\.section) == ["Вимоги", "Оформлення"])
        #expect(pages[1].text.contains("Параметр | Значення"))
        #expect(pages[0].text.contains("Поля 2 см."))
    }

    @Test func pptxSlidesInOrderWithNotesAndPictures() throws {
        let folder = try FixtureFactory.folder()
        let slides = (1...12).map { (text: "Слайд \($0)\nПідзаголовок", notes: $0 == 2 ? "Сказати про батарею" : "", picture: $0 == 3) }
        let pages = try PPTXExtractor().extract(from: FixtureFactory.pptx(slides: slides, in: folder)).pages
        #expect(pages.count == 12)
        #expect(pages[9].text.hasPrefix("Слайд 10"))
        #expect(pages[1].text.contains("Speaker notes: Сказати про батарею"))
        #expect(pages[2].image != nil)
        #expect(pages[0].image == nil)
    }

    @Test func csvIsPagedAndCappedWithTheHeaderOnEveryPage() {
        let rows = (1...2_500).map { "\($0),\"значення, з комою\",\($0 * 2)" }
        let extraction = CSVExtractor.extraction(from: "id,назва,число\n" + rows.joined(separator: "\n"))
        let pages = extraction.pages
        #expect(pages.count == Budgets.tableMaxRows / Budgets.tableRowsPerPage)
        #expect(pages.allSatisfy { $0.text.hasPrefix("id | назва | число") })
        #expect(pages[0].text.contains("1 | значення, з комою | 2"))
        #expect(extraction.tableRowCount == 2_501)
    }

    @Test(arguments: ["talk.mp4", "voice.m4a", "bundle.zip", "deck.key", "sheet.xlsx", "old.doc"])
    func unsupportedFormatsAreRefusedWithAdvice(name: String) {
        #expect(throws: IngestionError.self) { try FormatRegistry.format(of: URL(fileURLWithPath: "/tmp/" + name)) }
    }

    @Test func pdfTextIsReadPerPage() throws {
        let folder = try FixtureFactory.folder()
        let url = try FixtureFactory.pdf([.init(text: FixtureFactory.prose(1)), .init(text: FixtureFactory.prose(2))], in: folder)
        let pages = try PDFExtractor().extract(from: url).pages
        #expect(pages.count == 2)
        #expect(pages[1].text.contains("Сторінка 2"))
    }
}

struct VisualPageDetectorTests {
    private func page(_ spec: FixtureFactory.PDFPageSpec) throws -> PDFPage {
        let url = try FixtureFactory.pdf([spec], in: try FixtureFactory.folder())
        return try #require(PDFDocument(url: url)?.page(at: 0))
    }

    private func isVisual(_ text: String, _ drawing: FixtureFactory.Drawing) throws -> Bool {
        let page = try page(.init(text: text, drawing: drawing))
        return VisualPageDetector.isVisual(textCharacters: (page.string ?? "").count, shapes: VisualPageDetector.inkShapes(of: page),
                                           pageSize: page.bounds(for: .mediaBox).size)
    }

    /// Proves a decoration fixture really leaves its marks after text masking.
    private func shapeCount(_ text: String, _ drawing: FixtureFactory.Drawing) throws -> Int {
        VisualPageDetector.inkShapes(of: try page(.init(text: text, drawing: drawing))).count
    }

    private let shortProse = FixtureFactory.prose(1, paragraphs: 3)
    private let fullProse = FixtureFactory.prose(1, paragraphs: 10)

    @Test func threeOutlinedBoxesWithArrowsAreVisual() throws {
        #expect(try isVisual(shortProse, .outlinedBoxesWithArrows))
    }

    @Test func aRuledTableWithTextInItsCellsIsVisual() throws {
        #expect(try isVisual(shortProse, .ruledTableWithText))
    }

    @Test func aChartWithThinAxesIsVisual() throws {
        #expect(try isVisual(shortProse, .lineChart))
    }

    @Test func plainTextIsNotVisual() throws {
        #expect(try !isVisual(FixtureFactory.prose(1, paragraphs: 12), .none))
    }

    @Test func textWithOneHorizontalRuleIsNotVisual() throws {
        #expect(try !isVisual(FixtureFactory.prose(1, paragraphs: 4), .horizontalRule))
    }

    @Test func textBetweenTwoSectionDividersIsNotVisual() throws {
        #expect(try shapeCount(FixtureFactory.prose(1, paragraphs: 4), .sectionDividers) == 2)
        #expect(try !isVisual(FixtureFactory.prose(1, paragraphs: 4), .sectionDividers))
    }

    @Test func textInsideAPageBorderIsNotVisual() throws {
        #expect(try !isVisual(fullProse, .pageBorder))
    }

    @Test func textWithHeaderAndFooterLinesIsNotVisual() throws {
        #expect(try shapeCount(fullProse, .headerFooterLines) == 2)
        #expect(try !isVisual(fullProse, .headerFooterLines))
    }

    @Test func aSmallLogoInACornerIsNotVisual() throws {
        #expect(try shapeCount(fullProse, .cornerLogo) == 2)
        #expect(try !isVisual(fullProse, .cornerLogo))
    }

    @Test func textWithFilledDiagramBlocksIsVisual() throws {
        #expect(try isVisual(shortProse, .diagram))
    }

    @Test func aPictureOnlyPageIsVisual() throws {
        #expect(try isVisual("", .photo))
    }

    @Test func aRuledTableIsVisual() throws {
        #expect(try isVisual(shortProse, .ruledTable))
    }

    @Test func textLeavesNoShapesOnceMasked() throws {
        #expect(VisualPageDetector.inkShapes(of: try page(.init(text: FixtureFactory.prose(1, paragraphs: 12)))).isEmpty)
    }

    @Test func officeRelationshipTargetsResolveParentFolders() {
        #expect(OfficeArchive.resolve("../notesSlides/notesSlide2.xml", from: "ppt/slides") == "ppt/notesSlides/notesSlide2.xml")
    }
}
