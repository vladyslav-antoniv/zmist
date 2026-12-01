import Foundation

/// What every conversation's answers share: the provider, the books and the
/// source of materials.
public struct AnswerEnvironment: Sendable {
    public let provider: any AnswerProvider
    public let usage: any UsageRecorder
    public let ledger: any CostLedger
    public let settings: any SettingsStore
    public let conversations: any ConversationStore
    public let database: AppDatabase
    /// The space and its materials for a conversation. Stage 4 adds files.
    public let context: @Sendable (Space, Int64) async throws -> AnswerContext
    public let materials: (any MaterialAnswerSource)?
    public let workTools: (any WorkToolsSource)?

    public init(
        provider: any AnswerProvider, usage: any UsageRecorder, ledger: any CostLedger, settings: any SettingsStore,
        conversations: any ConversationStore, database: AppDatabase,
        context: @escaping @Sendable (Space, Int64) async throws -> AnswerContext = { space, _ in AnswerContext(space: space) },
        materials: (any MaterialAnswerSource)? = nil, workTools: (any WorkToolsSource)? = nil
    ) {
        self.materials = materials
        self.workTools = workTools
        self.provider = provider
        self.usage = usage
        self.ledger = ledger
        self.settings = settings
        self.conversations = conversations
        self.database = database
        self.context = context
    }

    func dependencies(space: Space, conversationId: Int64) -> AnswerDependencies {
        let context = self.context
        return AnswerDependencies(
            provider: provider, conversations: conversations, usage: usage, ledger: ledger, settings: settings,
            context: { try await context(space, conversationId) }, materials: materials, workTools: workTools
        )
    }
}
