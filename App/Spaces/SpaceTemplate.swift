import SwiftUI
import ZmistCore

/// The three starting points under "No spaces yet" (screen 3).
enum SpaceTemplate: CaseIterable, Identifiable {
    case study, work, empty

    var id: Self { self }

    var title: String {
        switch self {
        case .study: String(localized: "Study")
        case .work: String(localized: "Work")
        case .empty: String(localized: "Empty")
        }
    }

    func makeSpace() -> Space {
        switch self {
        case .study:
            Space(
                name: title, icon: .book,
                description: String(localized: "Classes and defenses: course projects, labs, presentations. Answer as a student — short and to the point."),
                detailedModel: .sonnet,
                otherSideName: String(localized: "Teacher")
            )
        case .work:
            Space(
                name: title, icon: .briefcase,
                description: String(localized: "Meetings with the team and clients. Answer as a colleague: facts first, then the next step."),
                detailedModel: .opus
            )
        case .empty:
            Space(name: String(localized: "New space"), icon: .chat)
        }
    }
}

struct SpaceTemplateChips: View {
    let onPick: (SpaceTemplate) -> Void

    var body: some View {
        HStack {
            ForEach(SpaceTemplate.allCases) { template in
                Button(template.title) { onPick(template) }
                    .buttonStyle(.bordered)
                    .clipShape(Capsule())
            }
        }
    }
}

struct SpaceIconView: View {
    let icon: SpaceIcon
    var selected = false

    var body: some View {
        Image(systemName: icon.systemImage)
            .frame(width: 32, height: 32)
            .foregroundStyle(selected ? Color(nsColor: .windowBackgroundColor) : Color.primary)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.primary : Color.secondary.opacity(0.15)))
    }
}
