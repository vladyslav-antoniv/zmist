/// The Claude models Zmist calls. The raw value is the API model id.
public enum ClaudeModel: String, Sendable, Codable, CaseIterable {
    case haiku = "claude-haiku-5-5"
    case sonnet = "claude-sonnet-5-5"
    case opus = "claude-opus-5-5"

    /// Only Haiku may carry `cache_control` (CLAUDE.md «Core guardrails»).
    public var allowsCaching: Bool { self == .haiku }
}

/// The model a space uses for detailed answers (1.0 spec §1.3 «Spaces»).
public enum DetailedModel: String, Sendable, Codable, CaseIterable {
    case opus
    case sonnet

    public var claudeModel: ClaudeModel {
        switch self {
        case .opus: .opus
        case .sonnet: .sonnet
        }
    }
}
