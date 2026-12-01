import AppKit
import ScreenCaptureKit

/// `SCScreenshotManager` on the display under the mouse. Needs the screen
/// recording permission, asked at the first screenshot (1.0 spec §2.2).
/// Compiled, not exercised: it needs a permission dialog.
public struct ScreenCaptureKitScreenshotter: Screenshotter {
    public init() {}

    public func capture(_ kind: ScreenshotKind) async throws -> CGImage {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else { throw ScreenshotError.permissionMissing }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw ScreenshotError.captureFailed(error.localizedDescription)
        }
        let mouse = NSEvent.mouseLocation
        guard let display = content.displays.first(where: { $0.frame.contains(mouse) }) ?? content.displays.first else {
            throw ScreenshotError.noDisplay
        }
        let ownApp = content.applications.filter { $0.bundleIdentifier == Bundle.main.bundleIdentifier }
        let excluded: [SCRunningApplication]
        switch kind {
        case .fullScreen(let includeZmist): excluded = includeZmist ? [] : ownApp
        case .region: excluded = ownApp
        }
        let filter = SCContentFilter(display: display, excludingApplications: excluded, exceptingWindows: [])
        let configuration = SCStreamConfiguration()
        let scale = Double(filter.pointPixelScale)
        configuration.width = Int(Double(display.width) * scale)
        configuration.height = Int(Double(display.height) * scale)
        configuration.showsCursor = false
        let image: CGImage
        do {
            image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        } catch {
            throw ScreenshotError.captureFailed(error.localizedDescription)
        }
        guard case .region(let region) = kind else { return image }
        // AppKit points grow upward; image rows grow downward.
        let flipped = CGRect(x: region.minX, y: display.frame.maxY - region.maxY, width: region.width, height: region.height)
        let bounds = CGRect(x: display.frame.minX, y: 0, width: display.frame.width, height: display.frame.height)
        let rect = PendingImageMaker.pixelRect(for: flipped, displayBounds: bounds, imageWidth: image.width, imageHeight: image.height)
        guard let cropped = image.cropping(to: rect) else { throw ScreenshotError.captureFailed("empty region") }
        return cropped
    }
}
