import SwiftUI
import ZmistCore

/// Screen 15: what this conversation cost, and today against the limit.
struct CostsView: View {
    let model: ConversationModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: Layout.spacing) {
                HStack {
                    Text("Costs · this conversation").font(.headline)
                    Spacer()
                    Text(model.totalCost(at: context.date)?.formatted ?? "…").foregroundStyle(.secondary)
                }
                if let breakdown = model.answers?.breakdown {
                    row("Speech recognition", detail: transcriptionDetail(breakdown, now: context.date),
                        money: breakdown.row(.transcription).total + model.transcriptionCost(at: context.date))
                    row("Quick answers", detail: String(localized: "\(breakdown.row(.quickAnswers).count) × Haiku 5.5"), money: breakdown.row(.quickAnswers).total)
                    row("Detailed answers", detail: detailedDetail(breakdown.row(.detailedAnswers)), money: breakdown.row(.detailedAnswers).total)
                    row("File preparation", detail: String(localized: "slide descriptions and maps · once"), money: breakdown.row(.filePreparation).total)
                } else if let error = model.answers?.costError {
                    Text("Costs could not be read: \(error)").foregroundStyle(Color.zmistAccent)
                }
                if let spent = model.answers?.spentToday, let limit = model.answers?.limitToday {
                    SectionHeader(title: "Today")
                    HStack {
                        Text("\(spent.formatted) of \(limit.formatted)")
                        Spacer()
                        Text("\(Int(spent.dollars / max(limit.dollars, 0.000_001) * 100))%")
                    }
                    ProgressView(value: min(spent.dollars, limit.dollars), total: max(limit.dollars, 0.000_001))
                        .tint(model.answers?.limitState == .normal ? Color.primary : Color.zmistAccent)
                }
            }
            .padding()
        }
        .frame(width: Layout.panelWidth)
        .task { await model.answers?.refreshLimit() }
    }

    private func transcriptionDetail(_ breakdown: CostBreakdown, now: Date) -> String {
        let minutes = Int(model.elapsed(at: now).seconds / 60)
        return String(localized: "\(minutes) min · two channels")
    }

    /// "6 × Sonnet 5.5 · ≈4 cents each".
    private func detailedDetail(_ row: CostBreakdown.Row) -> String {
        let models = row.models.compactMap(ClaudeModel.init(rawValue:)).filter { $0 != .haiku }.map(ModelName.text).sorted().joined(separator: ", ")
        var parts = [String(localized: "\(row.count) × \(models)")]
        if let average = row.averagePerAnswer { parts.append(String(localized: "≈\(average.formatted) each")) }
        return parts.joined(separator: " · ")
    }

    private func row(_ title: LocalizedStringKey, detail: String, money: Money) -> some View {
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(money.formatted)
            }
        }
    }
}
