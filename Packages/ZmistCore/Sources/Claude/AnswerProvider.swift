import Foundation

/// A place in an original page the model cited (`search_result_location`).
public struct Citation: Sendable, Equatable, Codable {
    public let source: String
    public let title: String
    public let citedText: String
}

/// What streams out of one request.
public enum AnswerEvent: Sendable, Equatable {
    case text(String)
    case citation(Citation)
    /// The request is over. `content` is the assistant turn as the model
    /// wrote it, for a tool round; `usage` is what it cost.
    case finished(stopReason: String, usage: TokenUsage, content: [ContentBlock])
}

public enum ClaudeError: Error, Equatable, Sendable {
    case missingKey
    case invalidKey
    case balanceEmpty
    case spendCapReached
    case rateLimited
    case overloaded
    case serverError(Int)
    case permissionDenied(String)
    case badRequest(String)
    case unreachable(String)
    /// The response broke the protocol; the text says where.
    case malformedResponse(String)
    /// The stream ended without a `usage` block: the cost is unknown.
    case usageMissing
    /// Opus or Sonnet reported a cache write — forbidden by the guardrails.
    case cacheWriteOnDetailedModel(tokens: Int)

    /// Worth the one automatic retry (1.0 spec §6.3 «Model overloaded»).
    public var isRetryable: Bool {
        switch self {
        case .rateLimited, .overloaded, .serverError, .unreachable: true
        default: false
        }
    }
}

/// Sends requests to Claude. The app uses `ClaudeClient`; tests a fake.
public protocol AnswerProvider: Sendable {
    func streamAnswer(_ request: ClaudeRequest) -> AsyncThrowingStream<AnswerEvent, Error>
}

/// Counts tokens with `count_tokens` (free). Weights come only from here
/// (1.0 spec §7.3), never from a character estimate.
public protocol TokenCounter: Sendable {
    func countTokens(_ request: ClaudeRequest) async throws -> Int
}
