import CoreGraphics
import Testing
@testable import ZmistCore

/// A 1512×982 laptop with a 25-point menu bar; the panel is 420×110.
struct FloatingPanelGeometryTests {
    private let laptop = CGRect(x: 0, y: 0, width: 1_512, height: 957)
    private let size = CGSize(width: 420, height: 110)

    @Test func aSavedFrameOnAConnectedScreenIsKept() {
        let saved = CGRect(x: 200, y: 300, width: 500, height: 240)
        #expect(FloatingPanelGeometry.openingFrame(saved: saved, size: size, visibleFrames: [laptop], fallbackScreen: laptop, margin: 20) == saved)
    }

    @Test(arguments: [CGRect(x: 1_600, y: 300, width: 500, height: 240), nil])
    func aFrameOffEveryScreenOrNoneOpensInTheTopRightCorner(_ saved: CGRect?) {
        let frame = FloatingPanelGeometry.openingFrame(saved: saved, size: size, visibleFrames: [laptop], fallbackScreen: laptop, margin: 20)
        #expect(frame == CGRect(x: 1_072, y: 827, width: 420, height: 110))
    }

    @Test(arguments: [(110, 200, 383, 200), (110, 900, 383, 383), (300, 150, 383, 300), (500, 900, 383, 500)] as [(CGFloat, CGFloat, CGFloat, CGFloat)])
    func theHeightGrowsToTheTextUpToTheLimitAndNeverShrinks(_ current: CGFloat, _ needed: CGFloat, _ limit: CGFloat, _ expected: CGFloat) {
        #expect(FloatingPanelGeometry.grownHeight(current: current, needed: needed, limit: limit) == expected)
    }
}
