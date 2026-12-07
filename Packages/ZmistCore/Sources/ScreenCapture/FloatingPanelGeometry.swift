import CoreGraphics

/// Where the floating panel (screen 10) stands and how tall it is, in AppKit
/// screen coordinates.
public enum FloatingPanelGeometry {
    /// The saved frame if its middle is on a connected screen; otherwise the
    /// top-right corner of `fallbackScreen`, `margin` from its edges.
    public static func openingFrame(saved: CGRect?, size: CGSize, visibleFrames: [CGRect], fallbackScreen: CGRect, margin: CGFloat) -> CGRect {
        if let saved, visibleFrames.contains(where: { $0.contains(CGPoint(x: saved.midX, y: saved.midY)) }) {
            return saved
        }
        return CGRect(x: fallbackScreen.maxX - size.width - margin, y: fallbackScreen.maxY - size.height - margin,
                      width: size.width, height: size.height)
    }

    /// The panel grows to the height its text needs, up to `limit`; it never
    /// shrinks, so a height the user chose stays until more text needs more.
    public static func grownHeight(current: CGFloat, needed: CGFloat, limit: CGFloat) -> CGFloat {
        max(current, min(needed, limit))
    }
}
