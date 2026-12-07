import Foundation

/// The detailed model's tools: at most one round (1.0 spec §4.3 step 6).
enum AnswerTools {
    static let openPages = ToolDefinition(
        name: "open_pages",
        description: "Open original pages by tag when the pages you have do not hold the answer but the map shows where it is. Example: \"f1:12,f1:13\".",
        inputSchemaJSON: #"{"type":"object","properties":{"pages":{"type":"string","description":"Page tags, comma separated"}},"required":["pages"],"additionalProperties":false}"#
    )
    static let search = ToolDefinition(
        name: "search",
        description: "Search the user's files for words when no page you have covers the question.",
        inputSchemaJSON: #"{"type":"object","properties":{"query":{"type":"string"}},"required":["query"],"additionalProperties":false}"#
    )
    static let all = [openPages, search]

    /// Runs the tool calls of one assistant turn; a failed call is an error result, not a dropped one.
    static func results(for content: [ContentBlock], materials: any MaterialAnswerSource, space: Space, conversationId: Int64) async -> [ContentBlock] {
        var results: [ContentBlock] = []
        for case .toolUse(let id, let name, let input) in content {
            let arguments = (try? JSONSerialization.jsonObject(with: Data(input.utf8))) as? [String: Any] ?? [:]
            do {
                let pages: [ContentBlock]
                switch name {
                case openPages.name:
                    pages = try await materials.openPages(PageTagParser.parseList(arguments["pages"] as? String ?? ""), space: space, conversationId: conversationId)
                case search.name:
                    pages = try await materials.searchPages(arguments["query"] as? String ?? "", space: space, conversationId: conversationId)
                default:
                    results.append(.toolResult(toolUseId: id, content: [.text("Unknown tool \(name).")], isError: true))
                    continue
                }
                let content: [ContentBlock] = pages.isEmpty ? [.text("Nothing found.")] : pages
                results.append(.toolResult(toolUseId: id, content: content, isError: false))
            } catch {
                results.append(.toolResult(toolUseId: id, content: [.text("The tool failed: \(error)")], isError: true))
            }
        }
        return results
    }

    static let noMoreTools = "That was the one tool round. Answer now from the pages you have."
}
