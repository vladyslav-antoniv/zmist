import Foundation
import GRDB

/// Screen 25 «How the answer was built»: every paid step of one answer,
/// with time, tokens and price, read from `usage_log`.
public struct AnswerBuildStep: Sendable, Equatable {
    public let step: UsageStep
    public let model: String
    public let usage: TokenUsage
    public let milliseconds: Int64
    public let price: Money
}

public enum AnswerBuildLog {
    public static func steps(messageId: Int64, database: AppDatabase) async throws -> [AnswerBuildStep] {
        try await database.writer.read { db in
            try UsageEntry.filter(Column("message_id") == messageId).order(Column("id")).fetchAll(db).map {
                AnswerBuildStep(step: $0.step, model: $0.model, usage: $0.usage, milliseconds: $0.durationMilliseconds, price: $0.price)
            }
        }
    }
}

/// Where a quote sits in a page's text, for the source preview (screen 24).
public enum QuoteLocator {
    public static func range(of quote: String, in text: String) -> Range<String.Index>? {
        let trimmed = quote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return text.range(of: trimmed) ?? text.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive])
    }
}
