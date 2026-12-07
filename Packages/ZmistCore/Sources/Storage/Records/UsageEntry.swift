import Foundation
import GRDB

/// What a paid request was for. Groups the cost breakdown (1.0 spec §7.3).
public enum UsageStep: String, Codable, Sendable, CaseIterable {
    case transcription
    case cacheWarm = "cache_warm"
    case quickAnswer = "quick_answer"
    case pageSelection = "page_selection"
    case detailedAnswer = "detailed_answer"
    case rollingSummary = "rolling_summary"
    case afterCallSummary = "after_call_summary"
    case pageDescription = "page_description"
    case fileMap = "file_map"
}

/// One row of `usage_log`: one request and what it cost.
public struct UsageEntry: Sendable, Hashable, Identifiable, TableRecord, SnakeCaseRecord {
    public static let databaseTableName = "usage_log"

    public var id: Int64?
    public var conversationId: Int64?
    public var fileId: Int64?
    public var messageId: Int64?
    public var step: UsageStep
    /// A `ClaudeModel` raw value, or the Soniox model id.
    public var model: String
    public var inputTokens: Int
    public var cacheWriteFiveMinuteTokens: Int
    public var cacheWriteOneHourTokens: Int
    public var cacheReadTokens: Int
    public var outputTokens: Int
    public var audioMilliseconds: Int64
    public var startedAt: Date
    public var durationMilliseconds: Int64
    public var priceNanodollars: Int64

    public init(
        id: Int64? = nil,
        conversationId: Int64? = nil,
        fileId: Int64? = nil,
        messageId: Int64? = nil,
        step: UsageStep,
        model: String,
        usage: TokenUsage = TokenUsage(),
        audioMilliseconds: Int64 = 0,
        startedAt: Date,
        durationMilliseconds: Int64,
        price: Money
    ) {
        self.id = id
        self.conversationId = conversationId
        self.fileId = fileId
        self.messageId = messageId
        self.step = step
        self.model = model
        self.inputTokens = usage.inputTokens
        self.cacheWriteFiveMinuteTokens = usage.cacheWrite5mTokens
        self.cacheWriteOneHourTokens = usage.cacheWrite1hTokens
        self.cacheReadTokens = usage.cacheReadTokens
        self.outputTokens = usage.outputTokens
        self.audioMilliseconds = audioMilliseconds
        self.startedAt = startedAt
        self.durationMilliseconds = durationMilliseconds
        self.priceNanodollars = price.nanodollars
    }

    public var usage: TokenUsage {
        TokenUsage(
            inputTokens: inputTokens,
            cacheWrite5mTokens: cacheWriteFiveMinuteTokens,
            cacheWrite1hTokens: cacheWriteOneHourTokens,
            cacheReadTokens: cacheReadTokens,
            outputTokens: outputTokens
        )
    }

    public var price: Money { Money(nanodollars: priceNanodollars) }
}
