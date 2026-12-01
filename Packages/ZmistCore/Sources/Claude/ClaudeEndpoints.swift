import Foundation

enum ClaudeEndpoints {
    static let messages = URL(literal: "https://api.anthropic.com/v1/messages")
    static let countTokens = URL(literal: "https://api.anthropic.com/v1/messages/count_tokens")
    static let models = URL(literal: "https://api.anthropic.com/v1/models")
    static let apiVersion = "2023-06-01"
}
