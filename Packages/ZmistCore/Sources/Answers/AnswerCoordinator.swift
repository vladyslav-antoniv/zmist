import Foundation
import Observation

public struct AnswerDependencies: Sendable {
    public let provider: any AnswerProvider
    public let conversations: any ConversationStore
    public let usage: any UsageRecorder
    public let ledger: any CostLedger
    public let settings: any SettingsStore
    /// The space and its materials for the next request.
    public let context: @Sendable () async throws -> AnswerContext
    /// Files of the space and the conversation; nil before stage 4 wiring.
    public let materials: (any MaterialAnswerSource)?
    /// Jira, Confluence, Figma for detailed answers of spaces that turned them on.
    public let workTools: (any WorkToolsSource)?
    public let now: @Sendable () -> Date
    public let calendar: Calendar

    public init(
        provider: any AnswerProvider, conversations: any ConversationStore, usage: any UsageRecorder,
        ledger: any CostLedger, settings: any SettingsStore, context: @escaping @Sendable () async throws -> AnswerContext,
        materials: (any MaterialAnswerSource)? = nil, workTools: (any WorkToolsSource)? = nil,
        now: @escaping @Sendable () -> Date = { Date() }, calendar: Calendar = .current
    ) {
        self.materials = materials
        self.workTools = workTools
        self.provider = provider
        self.conversations = conversations
        self.usage = usage
        self.ledger = ledger
        self.settings = settings
        self.context = context
        self.now = now
        self.calendar = calendar
    }
}

/// Turns key presses into answer cards for one conversation (1.0 spec §4.1,
/// §4.3). A second press of the same kind cancels the unfinished answer;
/// a quick and a detailed answer can run side by side. A failed answer is a
/// card with the reason — the recording is never touched.
@MainActor
@Observable
public final class AnswerCoordinator {
    public private(set) var cards: [AnswerCard] = []
    public private(set) var limitState: DailyLimitState = .normal
    /// This conversation's spending from `usage_log`; nil until read.
    public private(set) var breakdown: CostBreakdown?
    public private(set) var spentToday: Money?
    public private(set) var limitToday: Money?
    public private(set) var costError: String?

    private let conversation: Conversation
    private let dependencies: AnswerDependencies
    private var running: [AnswerKind: (card: UUID, task: Task<Void, Never>)] = [:]
    /// The last quick answer's question and page tags, reused by selection (§4.2).
    private var lastQuick: (question: String, tags: [PageTag])?
    /// The last finished detailed question: asking it again is "Wider" (§4.3).
    private var lastDetailedQuestion: String?
    /// A screenshot went into an earlier answer; later ones get a mention.
    private var screenshotShared = false

    public init(conversation: Conversation, dependencies: AnswerDependencies) {
        self.conversation = conversation
        self.dependencies = dependencies
    }

    /// The only way an answer request comes to exist.
    public func handle(_ press: KeyPress, screenshot: PendingImage? = nil) async {
        cancel(press.kind)
        await refreshLimit()
        let model: ClaudeModel
        if press.kind == .detailed, let chosen = press.detailedModel { model = chosen.claudeModel } else { model = await answerModel(for: press.kind) }
        guard DailyLimit.allowsAnswers(limitState) else {
            append(failedCard(press, model: model, question: "", failure: .dailyLimitReached))
            return
        }
        guard let conversationId = conversation.id else { return }
        do {
            var messages = try await dependencies.conversations.messages(conversationId: conversationId)
            let question: String
            var questionId: Int64?
            switch press.origin {
            case .typed(let text):
                let row = StoredMessage(conversationId: conversationId, kind: .typedQuestion, text: text,
                                        startedAt: press.pressedAt, endedAt: press.pressedAt)
                questionId = try await dependencies.conversations.insertMessage(row)
                messages.append(row)
                question = text
            case .again(let text, let id):
                question = text
                questionId = id
            case .hotkey:
                guard let last = ConversationWindow.lastQuestion(in: messages) else {
                    append(failedCard(press, model: model, question: "", failure: .noQuestion))
                    return
                }
                question = last.text
                questionId = last.id
            }
            let context = try await dependencies.context()
            let wider = press.kind == .detailed && lastDetailedQuestion == question
            let card = AnswerCard(id: UUID(), createdAt: press.pressedAt, kind: press.kind, model: model,
                                  question: question, text: "", sources: [], citations: [], state: .streaming, questionId: questionId)
            append(card)
            let mention = screenshot == nil && screenshotShared
            if screenshot != nil { screenshotShared = true }
            let task = Task { [weak self] in
                guard let self else { return }
                do {
                    let plan = try await self.makePlan(press.kind, question: question, messages: messages, context: context,
                                                       screenshot: screenshot, mention: mention, wider: wider, detailedModel: press.detailedModel)
                    await self.run(plan, cardId: card.id, questionId: questionId, startedAt: press.pressedAt)
                } catch let refusal as ClaudeRequestRefusal {
                    self.update(card.id) { $0.state = .failed(.refused(refusal)) }
                } catch let error as ClaudeError {
                    self.update(card.id) { $0.state = .failed(.claude(error)) }
                } catch {
                    self.update(card.id) { $0.state = Task.isCancelled ? .stopped : .failed(.storage(String(describing: error))) }
                }
            }
            running[press.kind] = (card.id, task)
        } catch {
            append(failedCard(press, model: model, question: "", failure: .storage(String(describing: error))))
        }
    }

    /// Esc: stop every unfinished answer.
    public func stopAll() {
        cancel(.quick)
        cancel(.detailed)
    }

    public func refreshLimit() async {
        do {
            let check = try await DailyLimit.check(ledger: dependencies.ledger, settings: dependencies.settings,
                                                   now: dependencies.now(), calendar: dependencies.calendar)
            limitState = check.state
            spentToday = check.spent
            limitToday = check.limit
            if let id = conversation.id { breakdown = try await dependencies.ledger.breakdown(conversationId: id) }
            costError = nil
        } catch {
            // Unknown spend is not "under the limit": answers stay off and the reason shows.
            limitState = .reachedAsking
            costError = String(describing: error)
        }
    }

    /// "Yes, double it" on the daily-limit banner (screen 12).
    public func doubleDailyLimit() async {
        await answerLimitBanner { $0.dailyLimitDoubledOn = self.dependencies.now() }
    }

    /// "No": silent until tomorrow; recording goes on.
    public func declineDailyLimit() async {
        await answerLimitBanner { $0.dailyLimitDeclinedOn = self.dependencies.now() }
    }

    private func answerLimitBanner(_ change: (inout AppSettings) -> Void) async {
        do {
            var settings = try dependencies.settings.loadSettings()
            change(&settings)
            try dependencies.settings.saveSettings(settings)
        } catch {
            costError = String(describing: error)
        }
        await refreshLimit()
    }

    private func answerModel(for kind: AnswerKind) async -> ClaudeModel {
        if kind == .quick { return .haiku }
        return (try? await dependencies.context().space.detailedModel.claudeModel) ?? .opus
    }

    /// What one answer will send: the request, and for a detailed answer the
    /// selection it already paid for and whether tools are offered.
    struct Plan: Sendable {
        let request: ClaudeRequest
        let space: Space
        let selectionUsage: TokenUsage?
        let preparedTags: [PageTag]
        let attachmentId: Int64?
    }

    private func makePlan(_ kind: AnswerKind, question: String, messages: [StoredMessage], context: AnswerContext,
                          screenshot: PendingImage?, mention: Bool, wider: Bool, detailedModel: DetailedModel?) async throws -> Plan {
        let mentionBlocks: [ContentBlock] = mention ? [.text(Prompts.earlierScreenshot)] : []
        let now = dependencies.now()
        let conversationId = conversation.id ?? 0
        switch kind {
        case .quick:
            let window = ConversationWindow.select(conversation: conversation, messages: messages, window: Budgets.quickConversationWindow, now: now)
            let found = try await dependencies.materials?.quickPages(question: question, space: context.space, conversationId: conversationId) ?? []
            let request = HaikuPromptLayout.request(purpose: .quickAnswer, context: context, window: window, callStart: conversation.startedAt,
                                                    foundPages: found + mentionBlocks, screenshot: screenshot?.reduced, task: Prompts.quickTask(question: question))
            return Plan(request: request, space: context.space, selectionUsage: nil, preparedTags: [], attachmentId: screenshot?.attachmentId)
        case .detailed:
            let window = ConversationWindow.select(conversation: conversation, messages: messages, window: Budgets.detailedConversationWindow, now: now)
            let reused = lastQuick?.question == question ? lastQuick?.tags : nil
            let pages = try await dependencies.materials?.detailedPages(
                question: question, window: window, callStart: conversation.startedAt, space: context.space,
                conversationId: conversationId, reusedTags: reused, wider: wider
            )
            let request = DetailedPromptLayout.request(
                model: detailedModel ?? context.space.detailedModel, context: context, window: window, callStart: conversation.startedAt,
                pages: (pages?.blocks ?? []) + mentionBlocks, pageImages: pages?.images ?? [], screenshot: screenshot?.original, question: question,
                tools: dependencies.materials == nil ? [] : AnswerTools.all,
                workTools: try dependencies.workTools?.servers(for: context.space) ?? []
            )
            return Plan(request: request, space: context.space, selectionUsage: pages?.selectionUsage, preparedTags: pages?.tags ?? [],
                        attachmentId: screenshot?.attachmentId)
        }
    }

    /// Streams the answer; a detailed answer may use one tool round.
    private func run(_ plan: Plan, cardId: UUID, questionId: Int64?, startedAt: Date) async {
        var request = plan.request
        var usages: [TokenUsage] = []
        var stopReason = ""
        do {
            for round in 0...Budgets.detailedToolRounds {
                var content: [ContentBlock] = []
                for try await event in dependencies.provider.streamAnswer(request) {
                    switch event {
                    case .text(let piece): update(cardId) { $0.text += piece }
                    case .citation(let citation): update(cardId) { $0.citations.append(citation) }
                    case .finished(let stop, let usage, let blocks):
                        usages.append(usage)
                        stopReason = stop
                        content = blocks
                    }
                }
                guard stopReason == "tool_use", round < Budgets.detailedToolRounds, let materials = dependencies.materials,
                      let conversationId = conversation.id else { break }
                let results = await AnswerTools.results(for: content, materials: materials, space: plan.space, conversationId: conversationId)
                request = ClaudeRequest(
                    purpose: request.purpose, model: request.model, maxTokens: request.maxTokens, system: request.system,
                    messages: request.messages + [ClaudeMessage(role: .assistant, content: content),
                                                  ClaudeMessage(role: .user, content: results + [.text(AnswerTools.noMoreTools)])],
                    tools: request.tools, mcpServers: request.mcpServers
                )
            }
        } catch let error as ClaudeError {
            update(cardId) { $0.state = .failed(.claude(error)) }
        } catch let refusal as ClaudeRequestRefusal {
            update(cardId) { $0.state = .failed(.refused(refusal)) }
        } catch {
            update(cardId) { $0.state = Task.isCancelled ? .stopped : .failed(.storage(String(describing: error))) }
        }
        if running.values.contains(where: { $0.card == cardId }) {
            running = running.filter { $0.value.card != cardId }
        }
        guard !usages.isEmpty, cards.first(where: { $0.id == cardId })?.state == .streaming else {
            if Task.isCancelled { update(cardId) { $0.state = .stopped } }
            // A round that finished was billed even if a later one failed.
            await recordOrphanUsage(usages, request: plan.request, startedAt: startedAt)
            return
        }
        await complete(cardId, plan: plan, usages: usages, questionId: questionId, startedAt: startedAt)
    }

    private func complete(_ cardId: UUID, plan: Plan, usages: [TokenUsage], questionId: Int64?, startedAt: Date) async {
        let request = plan.request
        let prices = usages.map { Pricing.price(of: $0, model: request.model) }
        let selectionPrice = plan.selectionUsage.map { Pricing.price(of: $0, model: .haiku) }
        let total = prices.reduce(selectionPrice ?? .zero, +)
        let elapsed = dependencies.now().timeIntervalSince(startedAt)
        guard let card = cards.first(where: { $0.id == cardId }), let conversationId = conversation.id else { return }
        let split = PageTagParser.splitAnswer(card.text)
        let cited = card.citations.compactMap { PageAssembler.tag(fromSource: $0.source) }
        let sources = Array(NSOrderedSet(array: split.tags + cited).compactMap { $0 as? PageTag })
        let kind: MessageKind = request.purpose == .quickAnswer ? .quickAnswer : .detailedAnswer
        update(cardId) {
            $0.text = split.text
            $0.sources = sources
            $0.elapsed = .milliseconds(Int64(elapsed * 1_000))
            $0.cost = total
        }
        if kind == .quickAnswer { lastQuick = (card.question, split.tags) } else { lastDetailedQuestion = card.question }
        do {
            let answerId = try await dependencies.conversations.insertMessage(StoredMessage(
                conversationId: conversationId, kind: kind, text: split.text, startedAt: startedAt, endedAt: dependencies.now(),
                model: request.model, sources: sources, questionMessageId: questionId
            ))
            if let attachmentId = plan.attachmentId {
                try await dependencies.conversations.markAttachment(attachmentId, usedBy: answerId)
            }
            if let selection = plan.selectionUsage, let selectionPrice {
                try await dependencies.usage.recordUsage(UsageEntry(
                    conversationId: conversationId, messageId: answerId, step: .pageSelection, model: ClaudeModel.haiku.rawValue,
                    usage: selection, startedAt: startedAt, durationMilliseconds: 0, price: selectionPrice
                ))
            }
            for (usage, price) in zip(usages, prices) {
                try await dependencies.usage.recordUsage(UsageEntry(
                    conversationId: conversationId, messageId: answerId, step: request.purpose.usageStep, model: request.model.rawValue,
                    usage: usage, startedAt: startedAt, durationMilliseconds: Int64(elapsed * 1_000), price: price
                ))
            }
            // Finished means saved: the answer and what it cost are in the database.
            update(cardId) {
                $0.messageId = answerId
                $0.state = .finished
            }
        } catch {
            update(cardId) { $0.state = .failed(.storage(String(describing: error))) }
        }
        await refreshLimit()
    }

    private func recordOrphanUsage(_ usages: [TokenUsage], request: ClaudeRequest, startedAt: Date) async {
        guard let conversationId = conversation.id else { return }
        for usage in usages {
            do {
                try await dependencies.usage.recordUsage(UsageEntry(
                    conversationId: conversationId, step: request.purpose.usageStep, model: request.model.rawValue, usage: usage,
                    startedAt: startedAt, durationMilliseconds: 0, price: Pricing.price(of: usage, model: request.model)
                ))
            } catch {
                costError = String(describing: error)
            }
        }
    }

    private func cancel(_ kind: AnswerKind) {
        guard let current = running.removeValue(forKey: kind) else { return }
        current.task.cancel()
        update(current.card) { if $0.state == .streaming { $0.state = .stopped } }
    }

    private func append(_ card: AnswerCard) {
        cards.append(card)
    }

    private func update(_ id: UUID, _ change: (inout AnswerCard) -> Void) {
        guard let index = cards.firstIndex(where: { $0.id == id }) else { return }
        change(&cards[index])
    }

    private func failedCard(_ press: KeyPress, model: ClaudeModel, question: String, failure: AnswerFailure) -> AnswerCard {
        AnswerCard(id: UUID(), createdAt: press.pressedAt, kind: press.kind, model: model, question: question,
                   text: "", sources: [], citations: [], state: .failed(failure))
    }
}
