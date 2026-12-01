import SwiftUI

/// The rounded, outlined row every screen is built from.
struct Card<Content: View>: View {
    var dashed = false
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(Layout.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Layout.cardCorner)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Layout.cardCorner)
                    .strokeBorder(
                        Color(nsColor: .separatorColor),
                        style: StrokeStyle(lineWidth: 1, dash: dashed ? [4] : [])
                    )
            )
    }
}

/// The small gray caption above a group of cards.
struct SectionHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "✓ Allowed", "Missing", "✓ Works" at the end of a row.
struct StatusLabel: View {
    enum Tone { case good, bad, neutral }

    let text: LocalizedStringKey
    let tone: Tone

    var body: some View {
        switch tone {
        case .good:
            Label(text, systemImage: "checkmark")
                .font(.body.bold())
                .foregroundStyle(Color.zmistSuccess)
        case .bad:
            Text(text).font(.body.bold()).foregroundStyle(Color.zmistAccent)
        case .neutral:
            Text(text).foregroundStyle(.secondary)
        }
    }
}

/// The yellow box that says what macOS refused and how to fix it (screen 2).
struct WarningBox<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) { content }
            .padding(Layout.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Layout.cardCorner).fill(Color.zmistWarningBackground))
            .overlay(RoundedRectangle(cornerRadius: Layout.cardCorner).strokeBorder(Color.zmistWarningBorder))
    }
}

/// A full-window explanation of something that stops Zmist from working.
struct ProblemView: View {
    let title: LocalizedStringKey
    let detail: String
    let advice: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.spacing) {
            WarningBox {
                Text(title).font(.headline)
                Text(advice)
                Text(detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Spacer()
        }
        .padding()
    }
}

/// The primary filled button and the outlined secondary one of the mockups.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.bold())
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .foregroundStyle(Color(nsColor: .windowBackgroundColor))
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isEnabled ? Color.primary : Color.secondary.opacity(0.5))
            )
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.bold())
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
