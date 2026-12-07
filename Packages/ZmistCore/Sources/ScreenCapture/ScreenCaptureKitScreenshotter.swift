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
        // A region is taken on the screen it was dragged on; a full
        // screenshot on the screen under the mouse.
        let target = await MainActor.run { () -> (frame: CGRect, displayID: CGDirectDisplayID?)? in
            let point: CGPoint
            if case .region(let region) = kind { point = CGPoint(x: region.midX, y: region.midY) } else { point = NSEvent.mouseLocation }
            let screens = NSScreen.screens
            guard let index = ScreenGeometry.indexOfScreen(containing: point, frames: screens.map(\.frame)) else { return nil }
            let number = screens[index].deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return (screens[index].frame, number?.uint32Value)
        }
        guard let display = content.displays.first(where: { $0.displayID == target?.displayID }) ?? content.displays.first else {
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
        guard let screenFrame = target?.frame else { throw ScreenshotError.noDisplay }
        let onScreen = ScreenGeometry.pointsOnScreen(of: region, screenFrame: screenFrame)
        let bounds = CGRect(origin: .zero, size: screenFrame.size)
        let rect = PendingImageMaker.pixelRect(for: onScreen, displayBounds: bounds, imageWidth: image.width, imageHeight: image.height)
        guard let cropped = image.cropping(to: rect) else { throw ScreenshotError.captureFailed("empty region") }
        return cropped
    }
}
