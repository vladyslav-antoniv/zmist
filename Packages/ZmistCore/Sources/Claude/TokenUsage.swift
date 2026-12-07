/// The `usage` block of one Claude response.
public struct TokenUsage: Sendable, Hashable, Codable {
    public var inputTokens: Int
    public var cacheWrite5mTokens: Int
    public var cacheWrite1hTokens: Int
    public var cacheReadTokens: Int
    public var outputTokens: Int

    public init(
        inputTokens: Int = 0,
        cacheWrite5mTokens: Int = 0,
        cacheWrite1hTokens: Int = 0,
        cacheReadTokens: Int = 0,
        outputTokens: Int = 0
    ) {
        self.inputTokens = inputTokens
        self.cacheWrite5mTokens = cacheWrite5mTokens
        self.cacheWrite1hTokens = cacheWrite1hTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
    }

    public var cacheWriteTokens: Int { cacheWrite5mTokens + cacheWrite1hTokens }

    /// Everything the model read: the number Anthropic compares against the
    /// long-prompt threshold.
    public var promptTokens: Int { inputTokens + cacheWriteTokens + cacheReadTokens }
}
