import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// JPEG at most `Budgets.imageLongSidePixels` on the long side.
enum ImageEncoding {
    static func jpeg(_ image: CGImage, longSide: Int = Budgets.imageLongSidePixels) throws -> EncodedImage {
        let scale = min(1, Double(longSide) / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw IngestionError.unreadable("Could not resize the image.")
        }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { throw IngestionError.unreadable("Could not resize the image.") }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw IngestionError.unreadable("Could not encode JPEG.")
        }
        CGImageDestinationAddImage(destination, scaled, [kCGImageDestinationLossyCompressionQuality: Budgets.jpegQuality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw IngestionError.unreadable("Could not encode JPEG.") }
        return EncodedImage(jpeg: data as Data, pixelWidth: width, pixelHeight: height)
    }

    static func cgImage(from data: Data) throws -> CGImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else {
            throw IngestionError.unreadable("The image could not be decoded.")
        }
        return image
    }
}

/// JPG, PNG, HEIC: one photo, one visual page.
struct ImageExtractor: PageExtractor {
    func extract(from url: URL) throws -> Extraction {
        let data: Data
        do { data = try Data(contentsOf: url) } catch { throw IngestionError.unreadable(error.localizedDescription) }
        return Extraction(pages: [ExtractedPage(number: 1, text: "", image: try ImageEncoding.jpeg(try ImageEncoding.cgImage(from: data)))])
    }
}
