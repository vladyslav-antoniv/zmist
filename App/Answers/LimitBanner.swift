import SwiftUI
import ZmistCore

/// Screen 12: the daily limit is reached — double it or stay silent.
struct LimitBanner: View {
    let answers: AnswerCoordinator

    var body: some View {
        if answers.limitState == .reachedAsking, let limit = answers.limitToday {
            VStack(alignment: .leading, spacing: 8) {
                Text("Daily limit \(limit.formatted) reached").font(.headline)
                Text("If you raise it, today's limit becomes \((limit * 2).formatted). If not, recording and the conversation text continue, but Zmist will not answer until tomorrow.")
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("No") { Task { await answers.declineDailyLimit() } }.buttonStyle(SecondaryButtonStyle())
                    Button("Yes, raise it") { Task { await answers.doubleDailyLimit() } }
                        .buttonStyle(.borderedProminent).tint(Color.zmistAccent)
                }
            }
            .padding(Layout.cardPadding)
            .overlay(RoundedRectangle(cornerRadius: Layout.cardCorner).strokeBorder(Color.zmistAccent))
        }
    }
}
