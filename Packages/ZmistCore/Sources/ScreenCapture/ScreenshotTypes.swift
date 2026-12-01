import CoreGraphics
import Foundation

public enum ScreenshotKind: Sendable, Equatable {
    /// The whole screen, Zmist's own windows left out unless asked.
    case fullScreen(includeZmist: Bool)
    /// A rectangle the user dragged, in screen points.
    case region(CGRect)
}

public enum ScreenshotError: Error, Equatable, Sendable {
    case permissionMissing
    case noDisplay
    case captureFailed(String)
    case cancelled
}

/// Takes screenshots (1.0 spec §4.7). ScreenCaptureKit in the app.
public protocol Screenshotter: Sendable {
    func capture(_ kind: ScreenshotKind) async throws -> CGImage
}

/// Makes a pending image from a captured or pasted picture: the original for
/// the detailed model, a 1,280-pixel copy for the quick one.
public enum PendingImageMaker {
    public static func make(from image: CGImage) throws -> PendingImage {
        PendingImage(
            original: try ImageEncoding.jpeg(image, longSide: max(image.width, image.height)),
            reduced: try ImageEncoding.jpeg(image, longSide: Budgets.imageLongSidePixels)
        )
    }

    public static func make(fromData data: Data) throws -> PendingImage {
        try make(from: ImageEncoding.cgImage(from: data))
    }

    /// A region in screen points → pixels of a capture of the whole display.
    public static func pixelRect(for region: CGRect, displayBounds: CGRect, imageWidth: Int, imageHeight: Int) -> CGRect {
        let scaleX = Double(imageWidth) / displayBounds.width
        let scaleY = Double(imageHeight) / displayBounds.height
        let rect = CGRect(x: (region.minX - displayBounds.minX) * scaleX, y: (region.minY - displayBounds.minY) * scaleY,
                          width: region.width * scaleX, height: region.height * scaleY)
        return rect.integral.intersection(CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight))
    }
}
