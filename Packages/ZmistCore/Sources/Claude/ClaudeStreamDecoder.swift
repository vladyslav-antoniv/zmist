import Foundation

/// Turns the `data:` lines of a Messages API stream into `AnswerEvent`s and
/// rebuilds the assistant turn, block by block, for a tool round.
struct ClaudeStreamDecoder {
    private enum Builder {
        case text(String)
        case thinking(String, signature: String)
        case toolUse(id: String, name: String, json: String)
    }

    private var builders: [Int: Builder] = [:]
    private var usage: TokenUsage?
    private var stopReason = ""
    private let model: ClaudeModel
    private(set) var emittedText = false

    init(model: ClaudeModel) {
        self.model = model
    }

    /// One line of the response body. Returns what to show; throws on an
    /// error event or a broken message.
    mutating func consume(line: String) throws -> [AnswerEvent] {
        guard line.hasPrefix("data:") else { return [] }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard let object = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              let type = object["type"] as? String else {
            throw ClaudeError.malformedResponse("unreadable stream line")
        }
        switch type {
        case "message_start":
            if let message = object["message"] as? [String: Any], let raw = message["usage"] as? [String: Any] {
                usage = Self.usage(from: raw, merging: nil)
            }
        case "content_block_start":
            guard let index = object["index"] as? Int, let block = object["content_block"] as? [String: Any] else {
                throw ClaudeError.malformedResponse("content_block_start")
            }
            switch block["type"] as? String {
            case "text": builders[index] = .text(block["text"] as? String ?? "")
            case "thinking": builders[index] = .thinking(block["thinking"] as? String ?? "", signature: block["signature"] as? String ?? "")
            case "tool_use":
                builders[index] = .toolUse(id: block["id"] as? String ?? "", name: block["name"] as? String ?? "", json: "")
            default: break
            }
        case "content_block_delta":
            guard let index = object["index"] as? Int, let delta = object["delta"] as? [String: Any] else {
                throw ClaudeError.malformedResponse("content_block_delta")
            }
            return try apply(delta, at: index)
        case "message_delta":
            if let delta = object["delta"] as? [String: Any], let reason = delta["stop_reason"] as? String { stopReason = reason }
            if let raw = object["usage"] as? [String: Any] { usage = Self.usage(from: raw, merging: usage) }
        case "message_stop":
            return [try finish()]
        case "error":
            let error = object["error"] as? [String: Any]
            throw ClaudeErrorMapping.error(type: error?["type"] as? String ?? "", message: error?["message"] as? String ?? "", details: error?["details"] as? [String: Any])
        default:
            break
        }
        return []
    }

    private mutating func apply(_ delta: [String: Any], at index: Int) throws -> [AnswerEvent] {
        switch (delta["type"] as? String, builders[index]) {
        case ("text_delta", .text(let text)?):
            let piece = delta["text"] as? String ?? ""
            builders[index] = .text(text + piece)
            emittedText = emittedText || !piece.isEmpty
            return piece.isEmpty ? [] : [.text(piece)]
        case ("citations_delta", _):
            guard let raw = delta["citation"] as? [String: Any], raw["type"] as? String == "search_result_location" else { return [] }
            return [.citation(Citation(
                source: raw["source"] as? String ?? "", title: raw["title"] as? String ?? "", citedText: raw["cited_text"] as? String ?? ""
            ))]
        case ("thinking_delta", .thinking(let text, let signature)?):
            builders[index] = .thinking(text + (delta["thinking"] as? String ?? ""), signature: signature)
        case ("signature_delta", .thinking(let text, let signature)?):
            builders[index] = .thinking(text, signature: signature + (delta["signature"] as? String ?? ""))
        case ("input_json_delta", .toolUse(let id, let name, let json)?):
            builders[index] = .toolUse(id: id, name: name, json: json + (delta["partial_json"] as? String ?? ""))
        default:
            break
        }
        return []
    }

    mutating func finish() throws -> AnswerEvent {
        guard let usage else { throw ClaudeError.usageMissing }
        if !model.allowsCaching, usage.cacheWriteTokens > 0 {
            throw ClaudeError.cacheWriteOnDetailedModel(tokens: usage.cacheWriteTokens)
        }
        let content: [ContentBlock] = builders.keys.sorted().compactMap { index in
            switch builders[index] {
            case .text(let text)?: .text(text)
            case .thinking(let text, let signature)?: .thinking(text: text, signature: signature)
            case .toolUse(let id, let name, let json)?: .toolUse(id: id, name: name, inputJSON: json)
            case nil: nil
            }
        }
        return .finished(stopReason: stopReason, usage: usage, content: content)
    }

    /// Reads a `usage` object. A cache write without the TTL split is counted
    /// as 1-hour, the dearer price, so the meter never under-counts.
    static func usage(from raw: [String: Any], merging previous: TokenUsage?) -> TokenUsage {
        var usage = previous ?? TokenUsage()
        if let value = raw["input_tokens"] as? Int { usage.inputTokens = value }
        if let value = raw["cache_read_input_tokens"] as? Int { usage.cacheReadTokens = value }
        if let value = raw["output_tokens"] as? Int { usage.outputTokens = value }
        if let split = raw["cache_creation"] as? [String: Any] {
            usage.cacheWrite5mTokens = split["ephemeral_5m_input_tokens"] as? Int ?? 0
            usage.cacheWrite1hTokens = split["ephemeral_1h_input_tokens"] as? Int ?? 0
        } else if let total = raw["cache_creation_input_tokens"] as? Int {
            usage.cacheWrite5mTokens = 0
            usage.cacheWrite1hTokens = total
        }
        return usage
    }
}

enum ClaudeErrorMapping {
    static func error(status: Int, body: Data) -> ClaudeError {
        let object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        let error = object?["error"] as? [String: Any]
        let type = error?["type"] as? String ?? ""
        let message = error?["message"] as? String ?? "HTTP \(status)"
        switch status {
        case 401: return .invalidKey
        case 402: return .balanceEmpty
        case 403: return .permissionDenied(message)
        case 429: return Self.error(type: "rate_limit_error", message: message, details: error?["details"] as? [String: Any])
        case 529: return .overloaded
        case 500...: return .serverError(status)
        default: return type.isEmpty ? .badRequest(message) : Self.error(type: type, message: message, details: nil)
        }
    }

    static func error(type: String, message: String, details: [String: Any]?) -> ClaudeError {
        switch type {
        case "authentication_error": return .invalidKey
        case "billing_error": return .balanceEmpty
        case "permission_error": return .permissionDenied(message)
        case "rate_limit_error":
            return details?["error_code"] as? String == "enforced_spend_limit_reached" ? .spendCapReached : .rateLimited
        case "overloaded_error": return .overloaded
        case "api_error": return .serverError(500)
        default: return .badRequest(message)
        }
    }
}
