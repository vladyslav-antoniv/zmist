import Foundation

/// Everything about the space and its materials an answer may use. Stage 4
/// fills the materials; until then a space alone.
public struct AnswerContext: Sendable, Equatable {
    public let space: Space
    /// [3] page lines of every file's map.
    public let pageMaps: [ContentBlock]
    /// [4] the text of «reads in full» files, with counted weights.
    public let readsInFull: [ContentBlock]
    /// [5] materials of this conversation.
    public let conversationMaterials: [ContentBlock]
    /// Section lines of the files involved, for the detailed model.
    public let sectionMaps: [String]

    public init(space: Space, pageMaps: [ContentBlock] = [], readsInFull: [ContentBlock] = [],
                conversationMaterials: [ContentBlock] = [], sectionMaps: [String] = []) {
        self.space = space
        self.pageMaps = pageMaps
        self.readsInFull = readsInFull
        self.conversationMaterials = conversationMaterials
        self.sectionMaps = sectionMaps
    }
}

/// The Haiku requests of 1.0 spec §4.5: quick answer, page selection and the
/// cache warm-up share the system prefix byte for byte; the task goes last.
///
/// ```
/// system   [1] instruction  [2] space  [3] maps  [4] reads in full  ── breakpoint 1
///          [5] conversation materials                               ── breakpoint 2
/// messages [6] summary  [7] last 5 min  [8] found pages  [9] screenshot  [10] task
/// ```
public enum HaikuPromptLayout {
    public static func system(_ context: AnswerContext) -> [ContentBlock] {
        var shared: [ContentBlock] = [.text(Prompts.sharedHaikuInstruction), .text(Prompts.space(context.space))]
        shared += context.pageMaps + context.readsInFull
        var blocks = withBreakpoint(shared)
        if !context.conversationMaterials.isEmpty { blocks += withBreakpoint(context.conversationMaterials) }
        return blocks
    }

    public static func request(
        purpose: RequestPurpose, context: AnswerContext, window: ConversationWindow, callStart: Date,
        foundPages: [ContentBlock] = [], screenshot: EncodedImage? = nil, task: String
    ) -> ClaudeRequest {
        var content: [ContentBlock] = []
        if !window.summary.isEmpty { content.append(.text(Prompts.summaryHeader(window.summary))) }
        if !window.utterances.isEmpty { content.append(.text(Prompts.transcriptHeader(window.transcript(since: callStart)))) }
        content += foundPages
        if let screenshot { content.append(.image(jpeg: screenshot.jpeg, pixelWidth: screenshot.pixelWidth, pixelHeight: screenshot.pixelHeight)) }
        content.append(.text(task))
        let maxTokens: Int
        switch purpose {
        case .quickAnswer: maxTokens = Budgets.quickAnswerMaxTokens
        case .pageSelection: maxTokens = Budgets.pageSelectionMaxTokens
        default: maxTokens = 0
        }
        return ClaudeRequest(purpose: purpose, model: .haiku, maxTokens: maxTokens, system: system(context),
                             messages: [ClaudeMessage(role: .user, content: content)])
    }

    /// The warm-up: the same prefix, nothing generated.
    public static func warmRequest(context: AnswerContext) -> ClaudeRequest {
        ClaudeRequest(purpose: .cacheWarm, model: .haiku, maxTokens: 0, system: system(context),
                      messages: [ClaudeMessage(role: .user, content: [.text("Ready.")])])
    }

    private static func withBreakpoint(_ blocks: [ContentBlock]) -> [ContentBlock] {
        guard case .text(let text, let weight, _)? = blocks.last else { return blocks }
        return blocks.dropLast() + [.text(text, weight: weight, cache: CacheBreakpoint())]
    }
}

/// The detailed request of 1.0 spec §4.5: no cache anywhere.
public enum DetailedPromptLayout {
    public static func request(
        model: DetailedModel, context: AnswerContext, window: ConversationWindow, callStart: Date,
        pages: [ContentBlock] = [], pageImages: [EncodedImage] = [], screenshot: EncodedImage? = nil,
        question: String, tools: [ToolDefinition] = [], workTools: [MCPServer] = []
    ) -> ClaudeRequest {
        var content: [ContentBlock] = []
        if !context.sectionMaps.isEmpty { content.append(.text(context.sectionMaps.joined(separator: "\n"))) }
        if !window.summary.isEmpty { content.append(.text(Prompts.summaryHeader(window.summary))) }
        if !window.utterances.isEmpty { content.append(.text(Prompts.transcriptHeader(window.transcript(since: callStart)))) }
        content += pages
        content += pageImages.map { .image(jpeg: $0.jpeg, pixelWidth: $0.pixelWidth, pixelHeight: $0.pixelHeight) }
        if let screenshot { content.append(.image(jpeg: screenshot.jpeg, pixelWidth: screenshot.pixelWidth, pixelHeight: screenshot.pixelHeight)) }
        content.append(.text(Prompts.detailedQuestion(question)))
        return ClaudeRequest(
            purpose: .detailedAnswer, model: model.claudeModel, maxTokens: Budgets.detailedAnswerMaxTokens(for: model.claudeModel),
            system: [.text(Prompts.detailedInstruction), .text(Prompts.space(context.space))]
                + (workTools.isEmpty ? [] : [.text(Prompts.workToolsInstruction)]),
            messages: [ClaudeMessage(role: .user, content: content)], tools: tools, mcpServers: workTools
        )
    }
}
