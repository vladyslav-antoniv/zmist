import Foundation

enum ClaudeEndpoints {
    static let messages = URL(literal: "https://api.anthropic.com/v1/messages")
    static let countTokens = URL(literal: "https://api.anthropic.com/v1/messages/count_tokens")
    static let models = URL(literal: "https://api.anthropic.com/v1/models")
    static let apiVersion = "2026-10-21"
    /// The MCP connector (docs/decisions/2026-12-01-work-tools.md).
    static let mcpConnectorBeta = "mcp-client-2025-11-20"
}
