import Foundation

/// Where a cache breakpoint ends. Only Haiku may carry one
/// (CLAUDE.md «Core guardrails»), always with the 1-hour TTL (1.0 spec §4.5).
public struct CacheBreakpoint: Sendable, Equatable, Encodable {
    let type = "ephemeral"
    let ttl = "1h"

    public init() {}
}

/// How sure we are of a block's size in tokens.
public enum TokenWeight: Sendable, Equatable {
    /// From `count_tokens` (file pages, descriptions).
    case counted(Int)
    /// From the text, at `Budgets.conservativeCharactersPerToken`.
    case estimated
}

/// One block of a request. Mirrors the Messages API content blocks Zmist uses.
public enum ContentBlock: Sendable, Equatable {
    case text(String, weight: TokenWeight = .estimated, cache: CacheBreakpoint? = nil)
    /// A JPEG, base64 in the request; nothing is uploaded for storage (§4.5).
    case image(jpeg: Data, pixelWidth: Int, pixelHeight: Int)
    /// An original page the model may cite (`zmist://f1/15`).
    case searchResult(source: String, title: String, text: String, weight: TokenWeight)
    case toolUse(id: String, name: String, inputJSON: String)
    case toolResult(toolUseId: String, content: [ContentBlock], isError: Bool)
    /// A thinking block from the model, sent back unchanged in a tool round.
    case thinking(text: String, signature: String)

    var cache: CacheBreakpoint? {
        if case .text(_, _, let cache) = self { return cache }
        return nil
    }
}

public struct ClaudeMessage: Sendable, Equatable {
    public enum Role: String, Sendable { case user, assistant }
    public let role: Role
    public let content: [ContentBlock]

    public init(role: Role, content: [ContentBlock]) {
        self.role = role
        self.content = content
    }
}

public struct ToolDefinition: Sendable, Equatable {
    public let name: String
    public let description: String
    /// The JSON schema, already serialized.
    public let inputSchemaJSON: String
}

/// What the request is for; names the `usage_log` step and decides the limits.
public enum RequestPurpose: Sendable, Equatable {
    case cacheWarm, quickAnswer, pageSelection, detailedAnswer, rollingSummary, afterCallSummary, pageDescription, fileMap

    public var usageStep: UsageStep {
        switch self {
        case .cacheWarm: .cacheWarm
        case .quickAnswer: .quickAnswer
        case .pageSelection: .pageSelection
        case .detailedAnswer: .detailedAnswer
        case .rollingSummary: .rollingSummary
        case .afterCallSummary: .afterCallSummary
        case .pageDescription: .pageDescription
        case .fileMap: .fileMap
        }
    }
}

/// A Messages API request as Zmist builds it.
public struct ClaudeRequest: Sendable, Equatable {
    public let purpose: RequestPurpose
    public let model: ClaudeModel
    public let maxTokens: Int
    public let system: [ContentBlock]
    public let messages: [ClaudeMessage]
    public let tools: [ToolDefinition]
    /// Work tools; detailed answers only (RequestGuard).
    public let mcpServers: [MCPServer]

    public init(purpose: RequestPurpose, model: ClaudeModel, maxTokens: Int, system: [ContentBlock], messages: [ClaudeMessage],
                tools: [ToolDefinition] = [], mcpServers: [MCPServer] = []) {
        self.purpose = purpose
        self.model = model
        self.maxTokens = maxTokens
        self.system = system
        self.messages = messages
        self.tools = tools
        self.mcpServers = mcpServers
    }

    var allBlocks: [ContentBlock] {
        system + messages.flatMap(\.content)
    }
}

public enum ClaudeRequestRefusal: Error, Equatable, Sendable {
    /// `cache_control` on Opus or Sonnet: a cache write there costs 2× input.
    case cacheOnDetailedModel
    /// Above `Budgets.haikuMaxInputTokens` the Haiku price is 5×.
    case haikuTooLarge(estimatedTokens: Int)
    case tooManyBreakpoints(Int)
    /// Work tools on anything but a detailed answer: the Haiku prefix and its ~1 s target.
    case workToolsOutsideDetailedAnswer
    /// Claude itself declined: `stop_reason` `refusal`, after the request was sent and billed.
    case declinedByClaude
}
