/// Checks a request against the cost guardrails before it leaves the Mac.
public enum RequestGuard {
    public static func check(_ request: ClaudeRequest) throws {
        let breakpoints = request.allBlocks.filter { $0.cache != nil }.count
        if breakpoints > 0, !request.model.allowsCaching { throw ClaudeRequestRefusal.cacheOnDetailedModel }
        if breakpoints > 4 { throw ClaudeRequestRefusal.tooManyBreakpoints(breakpoints) }
        if !request.mcpServers.isEmpty, request.purpose != .detailedAnswer { throw ClaudeRequestRefusal.workToolsOutsideDetailedAnswer }
        if request.model == .haiku {
            let estimate = estimatedInputTokens(request)
            if estimate > Budgets.haikuMaxInputTokens { throw ClaudeRequestRefusal.haikuTooLarge(estimatedTokens: estimate) }
        }
    }

    /// Counted weights where known, a conservative estimate elsewhere.
    public static func estimatedInputTokens(_ request: ClaudeRequest) -> Int {
        let toolText = request.tools.reduce(0) { $0 + $1.description.count + $1.inputSchemaJSON.count }
        return request.allBlocks.reduce(toolText / Budgets.conservativeCharactersPerToken) { $0 + tokens(of: $1) }
    }

    static func tokens(of block: ContentBlock) -> Int {
        switch block {
        case .text(let text, let weight, _), .searchResult(_, _, let text, let weight):
            if case .counted(let count) = weight { return count }
            return text.count / Budgets.conservativeCharactersPerToken
        case .image(_, let width, let height):
            return width * height / Budgets.imagePixelsPerToken
        case .toolUse(_, _, let input):
            return input.count / Budgets.conservativeCharactersPerToken
        case .toolResult(_, let content, _):
            return content.reduce(0) { $0 + tokens(of: $1) }
        case .thinking(let text, let signature):
            return (text.count + signature.count) / Budgets.conservativeCharactersPerToken
        }
    }
}
