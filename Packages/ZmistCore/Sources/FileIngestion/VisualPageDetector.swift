import CoreGraphics
import Foundation
import PDFKit

/// One connected piece of ink left on a page once its text is masked out.
struct InkShape: Equatable {
    /// In page points, origin at the page's lower left.
    var box: CGRect
    /// Ink deeper inside the box than a rule is thick: a grid, a curve, a
    /// filled area. An empty outline has none.
    var hasInterior: Bool
}

/// Decides which pages carry meaning in their image (1.0 spec §3.4) and
/// renders them. Nothing leaves the Mac.
enum VisualPageDetector {
    static func isVisual(textCharacters: Int, shapes: [InkShape], pageSize: CGSize) -> Bool {
        if textCharacters < Budgets.visualPageMinTextCharacters { return true }
        let content = shapes.filter { !isDecoration($0, pageSize: pageSize) }
        guard let first = content.first else { return false }
        let box = content.dropFirst().reduce(first.box) { $0.union($1.box) }
        return box.width * box.height > pageSize.width * pageSize.height * Budgets.visualPageShapeBoxShare
    }

    /// Rules, a page border and small marks in the margin say nothing about
    /// the page's content.
    static func isDecoration(_ shape: InkShape, pageSize: CGSize) -> Bool {
        let box = shape.box
        if min(box.width, box.height) <= Budgets.visualPageRuleMaxThicknessPoints { return true }
        let coverage = Budgets.visualPageBorderCoverage
        if !shape.hasInterior, box.width >= pageSize.width * coverage, box.height >= pageSize.height * coverage { return true }
        let isSmall = box.width * box.height < pageSize.width * pageSize.height * Budgets.visualPageSmallShapeShare
        return isSmall && isInMargin(box, pageSize: pageSize)
    }

    private static func isInMargin(_ box: CGRect, pageSize: CGSize) -> Bool {
        let bandX = pageSize.width * Budgets.visualPageMarginShare
        let bandY = pageSize.height * Budgets.visualPageMarginShare
        return box.maxX <= bandX || box.minX >= pageSize.width - bandX || box.maxY <= bandY || box.minY >= pageSize.height - bandY
    }

    static func inkShapes(of page: PDFPage) -> [InkShape] {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return [] }
        let scale = Double(Budgets.inkProbeLongSidePixels) / Double(max(bounds.width, bounds.height))
        let width = max(1, Int(bounds.width * scale))
        let height = max(1, Int(bounds.height * scale))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return [] }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -bounds.minX, y: -bounds.minY)
        page.draw(with: .mediaBox, to: context)
        context.setFillColor(gray: 1, alpha: 1)
        for rect in textRectangles(of: page) { context.fill(rect.insetBy(dx: -1, dy: -1)) }
        guard let data = context.data else { return [] }
        let pixels = UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height)
        let ruleBand = Int((Budgets.visualPageRuleMaxThicknessPoints * scale).rounded(.up))
        // CGContext rows run top to bottom; page points run bottom to top.
        return InkComponents.find(in: pixels, width: width, height: height, interiorBand: ruleBand).map { component in
            InkShape(
                box: CGRect(x: Double(component.minX) / scale, y: Double(height - 1 - component.maxY) / scale,
                            width: Double(component.maxX - component.minX + 1) / scale,
                            height: Double(component.maxY - component.minY + 1) / scale),
                hasInterior: component.hasInterior
            )
        }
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

/// Connected groups of dark pixels (8 neighbors) in a gray image.
enum InkComponents {
    struct Component {
        var minX: Int, minY: Int, maxX: Int, maxY: Int
        var hasInterior: Bool
    }

    static let darkBelow: UInt8 = 200

    static func find(in pixels: UnsafeBufferPointer<UInt8>, width: Int, height: Int, interiorBand: Int) -> [Component] {
        guard let firstDark = pixels.firstIndex(where: { $0 < darkBelow }) else { return [] }
        var seen = [Bool](repeating: false, count: pixels.count)
        var components: [Component] = []
        var stack: [Int] = []
        var members: [Int] = []
        for start in firstDark..<pixels.count where pixels[start] < darkBelow && !seen[start] {
            seen[start] = true
            stack.append(start)
            members.removeAll(keepingCapacity: true)
            var component = Component(minX: start % width, minY: start / width, maxX: start % width, maxY: start / width, hasInterior: false)
            while let index = stack.popLast() {
                members.append(index)
                let x = index % width, y = index / width
                component.minX = min(component.minX, x)
                component.maxX = max(component.maxX, x)
                component.minY = min(component.minY, y)
                component.maxY = max(component.maxY, y)
                for ny in max(0, y - 1)...min(height - 1, y + 1) {
                    for nx in max(0, x - 1)...min(width - 1, x + 1) {
                        let neighbor = ny * width + nx
                        if pixels[neighbor] < darkBelow && !seen[neighbor] {
                            seen[neighbor] = true
                            stack.append(neighbor)
                        }
                    }
                }
            }
            guard members.count >= Budgets.visualPageSpeckPixels else { continue }
            component.hasInterior = members.contains { index in
                let x = index % width, y = index / width
                return x - component.minX > interiorBand && component.maxX - x > interiorBand
                    && y - component.minY > interiorBand && component.maxY - y > interiorBand
            }
            components.append(component)
        }
        return components
    }
}
