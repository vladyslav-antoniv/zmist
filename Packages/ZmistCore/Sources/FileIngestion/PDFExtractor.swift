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

/// Decides which pages carry meaning in their image (1.0 spec §3.4) and
/// renders them. Nothing leaves the Mac.
enum VisualPageDetector {
    /// Almost no text, or ink outside the text above the threshold.
    static func isVisual(textCharacters: Int, inkShare: Double) -> Bool {
        textCharacters < Budgets.visualPageMinTextCharacters || inkShare > Budgets.visualPageInkShare
    }

    /// The share of the page that is ink once the text is masked out.
    static func inkShare(of page: PDFPage) -> Double {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return 0 }
        let scale = Double(Budgets.inkProbeLongSidePixels) / Double(max(bounds.width, bounds.height))
        let width = max(1, Int(bounds.width * scale))
        let height = max(1, Int(bounds.height * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        page.draw(with: .mediaBox, to: context)
        context.setFillColor(gray: 1, alpha: 1)
        for rect in textRectangles(of: page) { context.fill(rect.insetBy(dx: -1, dy: -1)) }
        guard let data = context.data else { return 0 }
        let pixels = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height)
        return inkShare(gray: pixels)
    }

    /// Pixels darker than light gray, as a share of all pixels.
    static func inkShare(gray pixels: UnsafeBufferPointer<UInt8>) -> Double {
        guard !pixels.isEmpty else { return 0 }
        let ink = pixels.reduce(0) { $0 + ($1 < 200 ? 1 : 0) }
        return Double(ink) / Double(pixels.count)
    }

    static func textRectangles(of page: PDFPage) -> [CGRect] {
        guard let selection = page.selection(for: page.bounds(for: .mediaBox)) else { return [] }
        return selection.selectionsByLine().map { $0.bounds(for: page) }.filter { !$0.isEmpty }
    }

    static func render(_ page: PDFPage) throws -> EncodedImage {
        let bounds = page.bounds(for: .mediaBox)
        let scale = Double(Budgets.imageLongSidePixels) / Double(max(bounds.width, bounds.height))
        let width = max(1, Int(bounds.width * scale))
        let height = max(1, Int(bounds.height * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw IngestionError.unreadable("Could not render the page.")
        }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        page.draw(with: .mediaBox, to: context)
        guard let image = context.makeImage() else { throw IngestionError.unreadable("Could not render the page.") }
        return try ImageEncoding.jpeg(image)
    }
}
