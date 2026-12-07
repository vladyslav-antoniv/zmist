import Foundation

public enum AfterCallSummaryError: Error, Equatable, Sendable {
    case nothingWasSaid
    case dailyLimitReached
}

/// Screen 13's summary, written by Haiku only when the user asks: the
/// summary key (⌃⌥E) or the button. Never by itself (guardrail).
public struct AfterCallSummarizer: Sendable {
    private let environment: AnswerEnvironment
    private let now: @Sendable () -> Date
    private let calendar: Calendar

    public init(environment: AnswerEnvironment, now: @escaping @Sendable () -> Date = { Date() }, calendar: Calendar = .current) {
        self.environment = environment
        self.now = now
        self.calendar = calendar
    }

    /// Writes, stores and returns the summary.
    public func writeSummary(conversationId: Int64) async throws -> String {
        let conversation = try await environment.conversations.conversation(id: conversationId)
        let messages = try await environment.conversations.messages(conversationId: conversationId)
        let spoken = messages.filter { $0.kind == .utterance || $0.kind == .typedQuestion }
        guard !spoken.isEmpty else { throw AfterCallSummaryError.nothingWasSaid }
        let check = try await DailyLimit.check(ledger: environment.ledger, settings: environment.settings, now: now(), calendar: calendar)
        guard DailyLimit.allowsAnswers(check.state) else { throw AfterCallSummaryError.dailyLimitReached }

        let tail = Self.newestPart(of: spoken, maxCharacters: Budgets.afterCallTranscriptMaxCharacters)
        let transcript = ConversationWindow(summary: "", utterances: tail).transcript(since: conversation.startedAt)
        let earlier = tail.count < spoken.count ? conversation.rollingSummary : ""
        let request = ClaudeRequest(
            purpose: .afterCallSummary, model: .haiku, maxTokens: Budgets.afterCallSummaryMaxTokens,
            system: [.text(Prompts.afterCallSummaryInstruction)],
            messages: [ClaudeMessage(role: .user, content: [.text(Prompts.afterCallSummaryTask(earlier: earlier, transcript: transcript))])]
        )
        let started = now()
        let result = try await BackgroundRequest.collect(request, provider: environment.provider)
        try await environment.usage.recordUsage(UsageEntry(
            conversationId: conversationId, step: .afterCallSummary, model: ClaudeModel.haiku.rawValue, usage: result.usage,
            startedAt: started, durationMilliseconds: Int64(now().timeIntervalSince(started) * 1_000),
            price: Pricing.price(of: result.usage, model: .haiku)
        ))
        let summary = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        try await environment.database.writer.write { db in
            try db.execute(sql: "UPDATE conversations SET after_call_summary = ? WHERE id = ?", arguments: [summary, conversationId])
        }
        return summary
    }

    /// The newest messages whose text fits, oldest first.
    static func newestPart(of messages: [StoredMessage], maxCharacters: Int) -> [StoredMessage] {
        var used = 0
        var kept: [StoredMessage] = []
        for message in messages.reversed() {
            used += message.text.count
            guard used <= maxCharacters else { break }
            kept.append(message)
        }
        return kept.reversed()
    }
}
