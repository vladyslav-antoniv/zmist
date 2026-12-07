import SwiftUI

enum Layout {
    /// Zmist lives in a narrow side panel next to the meeting window (1.0 spec §6).
    static let panelWidth: CGFloat = 380
    static let minPanelHeight: CGFloat = 420
    static let defaultPanelHeight: CGFloat = 640
    static let cardCorner: CGFloat = 12
    static let cardPadding: CGFloat = 12
    static let spacing: CGFloat = 8
    static let sectionSpacing: CGFloat = 16
    /// The floating panel over a presentation (screen 10).
    static let floatingPanelWidth: CGFloat = 420
    static let floatingPanelHeight: CGFloat = 110
    static let floatingPanelMinSize = CGSize(width: 240, height: 70)
    static let floatingPanelMargin: CGFloat = 20
    /// Longer text scrolls.
    static let floatingPanelMaxScreenShare: CGFloat = 0.4
    /// A press this close to the panel's edge resizes it instead of moving it.
    static let floatingPanelResizeEdge: CGFloat = 4
}

extension Color {
    /// The one accent color of docs/design/README.md: recording dot, answer
    /// label, links and the "on" state of a switch.
    static let zmistAccent = Color(red: 0xE8 / 255, green: 0x25 / 255, blue: 0x1A / 255)
    static let zmistSuccess = Color.green
    static let zmistWarningBackground = Color.yellow.opacity(0.15)
    static let zmistWarningBorder = Color.yellow.opacity(0.8)
}
