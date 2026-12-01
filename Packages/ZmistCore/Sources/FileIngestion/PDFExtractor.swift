import Foundation
import PDFKit

/// PDF with text: one page per PDF page, the text PDFKit finds on it.
struct PDFExtractor: PageExtractor {
    func extractPages(from url: URL) throws -> [ExtractedPage] {
        let document = try Self.open(url)
        return (0..<document.pageCount).compactMap { index in
            guard let page = document.page(at: index) else { return nil }
            return ExtractedPage(number: index + 1, text: (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    static func open(_ url: URL) throws -> PDFDocument {
        guard let document = PDFDocument(url: url) else { throw IngestionError.unreadable("PDFKit could not open the file.") }
        if document.isLocked || document.isEncrypted && !document.allowsCopying { throw IngestionError.passwordProtected }
        return document
    }
}
