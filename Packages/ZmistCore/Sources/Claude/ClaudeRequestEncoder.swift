import Foundation

/// Writes a `ClaudeRequest` as Messages API JSON. Keys are sorted: Foundation's
/// encoder otherwise orders them differently from run to run, and the tests
/// that compare the shared Haiku prefix byte for byte depend on stable bytes.
enum ClaudeRequestEncoder {
    static func body(for request: ClaudeRequest, stream: Bool) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Body(request: request, stream: stream))
    }

    /// The `count_tokens` body: the same request without sending options.
    static func countBody(for request: ClaudeRequest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Body(request: request, stream: nil, counting: true))
    }

    private struct Body: Encodable {
        let request: ClaudeRequest
        let stream: Bool?
        var counting = false

        enum Keys: String, CodingKey {
            case model, max_tokens, stream, system, messages, tools, thinking, output_config, mcp_servers
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(request.model.rawValue, forKey: .model)
            if !counting { try c.encode(request.maxTokens, forKey: .max_tokens) }
            if let stream { try c.encode(stream, forKey: .stream) }
            if !request.system.isEmpty { try c.encode(request.system.map(Block.init), forKey: .system) }
            try c.encode(request.messages.map(Message.init), forKey: .messages)
            let tools = try request.tools.map { try JSONValue.encoded(Tool($0)) } + request.mcpServers.map(ClaudeRequestEncoder.toolset)
            if !tools.isEmpty { try c.encode(tools, forKey: .tools) }
            if !request.mcpServers.isEmpty { try c.encode(request.mcpServers.map(ClaudeRequestEncoder.server), forKey: .mcp_servers) }
            switch ThinkingPolicy.setting(for: request) {
            case .disabled: try c.encode(["type": "disabled"], forKey: .thinking)
            case .betweenTools: try c.encode(["type": "between_tools"], forKey: .thinking)
            case .modelDefault: break
            }
            if let effort = ThinkingPolicy.effort(for: request) { try c.encode(["effort": effort], forKey: .output_config) }
        }
    }

    private static func server(_ server: MCPServer) -> JSONValue {
        .object([("type", .string("url")), ("url", .string(server.url.absoluteString)), ("name", .string(server.name)),
                 ("authorization_token", .string(server.token))])
    }

    /// Every tool off by default; only the read tools on.
    private static func toolset(_ server: MCPServer) -> JSONValue {
        .object([
            ("type", .string("mcp_toolset")),
            ("mcp_server_name", .string(server.name)),
            ("default_config", .object([("enabled", .bool(false))])),
            ("configs", .object(server.readTools.map { ($0, .object([("enabled", .bool(true))])) })),
        ])
    }

    private struct Message: Encodable {
        let message: ClaudeMessage
        enum Keys: String, CodingKey { case role, content }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            try c.encode(message.role.rawValue, forKey: .role)
            try c.encode(message.content.map(Block.init), forKey: .content)
        }
    }

    private struct Tool: Encodable {
        let name: String
        let description: String
        let input_schema: JSONValue
        init(_ tool: ToolDefinition) throws {
            name = tool.name
            description = tool.description
            input_schema = try JSONValue.parse(tool.inputSchemaJSON)
        }
    }

    private struct Block: Encodable {
        let block: ContentBlock
        enum Keys: String, CodingKey {
            case type, text, cache_control, source, title, content, citations, id, name, input
            case tool_use_id, is_error, thinking, signature
        }
        struct ImageSource: Encodable {
            let type = "base64"
            let media_type = "image/jpeg"
            let data: String
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: Keys.self)
            switch block {
            case .text(let text, _, let cache):
                try c.encode("text", forKey: .type)
                try c.encode(text, forKey: .text)
                if let cache { try c.encode(cache, forKey: .cache_control) }
            case .image(let jpeg, _, _):
                try c.encode("image", forKey: .type)
                try c.encode(ImageSource(data: jpeg.base64EncodedString()), forKey: .source)
            case .searchResult(let source, let title, let text, _):
                try c.encode("search_result", forKey: .type)
                try c.encode(source, forKey: .source)
                try c.encode(title, forKey: .title)
                try c.encode([Block(block: .text(text))], forKey: .content)
                try c.encode(["enabled": true], forKey: .citations)
            case .toolUse(let id, let name, let input):
                try c.encode("tool_use", forKey: .type)
                try c.encode(id, forKey: .id)
                try c.encode(name, forKey: .name)
                try c.encode(try JSONValue.parse(input.isEmpty ? "{}" : input), forKey: .input)
            case .toolResult(let id, let content, let isError):
                try c.encode("tool_result", forKey: .type)
                try c.encode(id, forKey: .tool_use_id)
                try c.encode(content.map(Block.init), forKey: .content)
                if isError { try c.encode(true, forKey: .is_error) }
            case .thinking(let text, let signature):
                try c.encode("thinking", forKey: .type)
                try c.encode(text, forKey: .thinking)
                try c.encode(signature, forKey: .signature)
            }
        }
    }
}

/// Thinking per model and purpose. Haiku answers in about a second, so its
/// thinking is off. Opus 5.5 cannot turn thinking off: it runs at effort
/// `low`. Sonnet 5.5 turns it off with `between_tools`.
enum ThinkingPolicy {
    enum Setting { case disabled, betweenTools, modelDefault }

    static func setting(for request: ClaudeRequest) -> Setting {
        switch request.model {
        case .haiku: .disabled
        case .sonnet: .betweenTools
        case .opus: .modelDefault
        }
    }

    static func effort(for request: ClaudeRequest) -> String? {
        request.model == .haiku ? nil : "low"
    }
}
