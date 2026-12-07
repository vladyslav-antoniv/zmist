import Foundation

/// The rolling summary, written by Haiku (1.0 spec §4.6). Background work
/// the spec allows; it is skipped in «Record only».
public struct HaikuSummaryWriter: SummaryWriter {
    private let provider: any AnswerProvider
    private let usage: any UsageRecorder
    private let conversationId: Int64

    public init(provider: any AnswerProvider, usage: any UsageRecorder, conversationId: Int64) {
        self.provider = provider
        self.usage = usage
        self.conversationId = conversationId
    }

    public func writeSummary(previous: String, utterances: [StoredMessage]) async throws -> String {
        guard let first = utterances.first else { return previous }
        let transcript = ConversationWindow(summary: "", utterances: utterances).transcript(since: first.startedAt)
        let request = ClaudeRequest(
            purpose: .rollingSummary, model: .haiku, maxTokens: Budgets.rollingSummaryMaxTokens,
            system: [.text(Prompts.summaryInstruction)],
            messages: [ClaudeMessage(role: .user, content: [.text(Prompts.summaryTask(previous: previous, transcript: transcript))])]
        )
        let started = Date()
        let result = try await BackgroundRequest.collect(request, provider: provider)
        try await usage.recordUsage(UsageEntry(
            conversationId: conversationId, step: .rollingSummary, model: ClaudeModel.haiku.rawValue, usage: result.usage,
            startedAt: started, durationMilliseconds: Int64(Date().timeIntervalSince(started) * 1_000),
            price: Pricing.price(of: result.usage, model: .haiku)
        ))
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Writes the shared Haiku prefix to the cache when recording starts
/// (1.0 spec §4.1), so the first quick answer reads instead of writing.
public struct CacheWarmer: Sendable {
    private let provider: any AnswerProvider
    private let usage: any UsageRecorder

    public init(provider: any AnswerProvider, usage: any UsageRecorder) {
        self.provider = provider
        self.usage = usage
    }

    /// Returns false when the prefix is too small to cache: nothing is sent.
    @discardableResult
    public func warm(context: AnswerContext, conversationId: Int64) async throws -> Bool {
        let request = HaikuPromptLayout.warmRequest(context: context)
        guard RequestGuard.estimatedInputTokens(request) >= Budgets.haikuMinimumCacheableTokens else { return false }
        let started = Date()
        let result = try await BackgroundRequest.collect(request, provider: provider)
        try await usage.recordUsage(UsageEntry(
            conversationId: conversationId, step: .cacheWarm, model: ClaudeModel.haiku.rawValue, usage: result.usage,
            startedAt: started, durationMilliseconds: Int64(Date().timeIntervalSince(started) * 1_000),
            price: Pricing.price(of: result.usage, model: .haiku)
        ))
        return true
    }
}

enum BackgroundRequest {
    static func collect(_ request: ClaudeRequest, provider: any AnswerProvider) async throws -> (text: String, usage: TokenUsage) {
        var text = ""
        var usage: TokenUsage?
        for try await event in provider.streamAnswer(request) {
            switch event {
            case .text(let piece): text += piece
            case .citation: break
            case .finished(_, let reported, _): usage = reported
            }
        }
        guard let usage else { throw ClaudeError.usageMissing }
        return (text, usage)
    }
}
