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
    /// The answer of each kind: its card id from the press on, its task once the request goes.
    private var running: [AnswerKind: (card: UUID, task: Task<Void, Never>?)] = [:]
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
    public func handle(_ press: KeyPress, screenshot: PendingImage? = nil, live: [LiveUtterance] = []) async {
        await handle(press, takeScreenshot: { screenshot }, live: live)
    }

    /// `takeScreenshot` is called once, when the card exists and its request
    /// will go: an answer that never starts leaves the image waiting.
    public func handle(_ press: KeyPress, takeScreenshot: () -> PendingImage?, live: [LiveUtterance] = []) async {
        cancel(press.kind)
        // Claimed before the first wait: a second press meanwhile cancels this
        // one instead of starting a second paid answer beside it.
        let cardId = UUID()
        running[press.kind] = (cardId, nil)
        await refreshLimit()
        let model: ClaudeModel
        if press.kind == .detailed, let chosen = press.detailedModel { model = chosen.claudeModel } else { model = await answerModel(for: press.kind) }
        guard isCurrent(cardId, press.kind) else { return }
        guard DailyLimit.allowsAnswers(limitState) else {
            release(cardId, press.kind)
            append(failedCard(press, model: model, question: "", failure: .dailyLimitReached))
            return
        }
        guard let conversationId = conversation.id else {
            release(cardId, press.kind)
            return
        }
        do {
            // Read again for every answer: the rolling summary is written during the call.
            let current = try await dependencies.conversations.conversation(id: conversationId)
            // Words still being said are not stored yet. Without them a key
            // pressed right after a question answers the line before it.
            let liveRows = live.filter { !$0.text.isEmpty }.map { line in
                StoredMessage(conversationId: conversationId, kind: .utterance, speaker: line.speaker, text: line.text,
                              startedAt: line.startedAt, endedAt: press.pressedAt)
            }
            var messages = ConversationWindow.merging(live: liveRows, into: try await dependencies.conversations.messages(conversationId: conversationId))
            guard isCurrent(cardId, press.kind) else { return }
            let question: String
            /// What the files are searched for: more than one short line.
            let retrieval: String
            var questionId: Int64?
            switch press.origin {
            case .typed(let text):
                let row = StoredMessage(conversationId: conversationId, kind: .typedQuestion, text: text,
                                        startedAt: press.pressedAt, endedAt: press.pressedAt)
                questionId = try await dependencies.conversations.insertMessage(row)
                messages.append(row)
                question = text
                retrieval = text
            case .again(let text, let id):
                question = text
                retrieval = text
                questionId = id
            case .hotkey:
                guard let last = ConversationWindow.lastQuestion(in: messages) else {
                    release(cardId, press.kind)
                    append(failedCard(press, model: model, question: "", failure: .noQuestion))
                    return
                }
                question = last.text
                retrieval = ConversationWindow.recentLines(in: messages)
                questionId = last.id
            }
            let context = try await dependencies.context()
            guard isCurrent(cardId, press.kind) else { return }
            let screenshot = takeScreenshot()
            let wider = press.kind == .detailed && lastDetailedQuestion == question
            let card = AnswerCard(id: cardId, createdAt: press.pressedAt, kind: press.kind, model: model,
                                  question: question, text: "", sources: [], citations: [], state: .streaming, questionId: questionId,
                                  screenshot: screenshot)
            append(card)
            let mention = screenshot == nil && screenshotShared
            let task = Task { [weak self] in
                guard let self else { return }
                do {
                    let plan = try await self.makePlan(press.kind, conversation: current, question: question, retrieval: retrieval, messages: messages,
                                                       context: context, screenshot: screenshot, mention: mention, wider: wider,
                                                       detailedModel: press.detailedModel)
                    await self.run(plan, cardId: card.id, questionId: questionId, startedAt: press.pressedAt)
                } catch {
                    await self.planFailed(error, cardId: card.id, kind: press.kind, startedAt: press.pressedAt)
                }
            }
            running[press.kind] = (cardId, task)
        } catch {
            release(cardId, press.kind)
            append(failedCard(press, model: model, question: "", failure: .storage(String(describing: error))))
        }
    }

    /// «Try again» or «Answer with Sonnet»: the card's question, with the image it carried.
    public func tryAgain(_ card: AnswerCard, detailedModel: DetailedModel? = nil) async {
        await handle(card.againPress(detailedModel: detailedModel), screenshot: card.screenshot)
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
        let hasScreenshot: Bool
    }

    private func makePlan(_ kind: AnswerKind, conversation current: Conversation, question: String, retrieval: String, messages: [StoredMessage],
                          context: AnswerContext, screenshot: PendingImage?, mention: Bool, wider: Bool,
                          detailedModel: DetailedModel?) async throws -> Plan {
        let mentionBlocks: [ContentBlock] = mention ? [.text(Prompts.earlierScreenshot)] : []
        let now = dependencies.now()
        let conversationId = current.id ?? 0
        switch kind {
        case .quick:
            let window = ConversationWindow.select(conversation: current, messages: messages, window: Budgets.quickConversationWindow, now: now)
            let found = try await dependencies.materials?.quickPages(question: retrieval, space: context.space, conversationId: conversationId) ?? []
            let request = HaikuPromptLayout.request(purpose: .quickAnswer, context: context, window: window, callStart: current.startedAt,
                                                    foundPages: found + mentionBlocks, screenshot: screenshot?.reduced, task: Prompts.quickTask(question: question))
            return Plan(request: request, space: context.space, selectionUsage: nil, preparedTags: [], attachmentId: screenshot?.attachmentId,
                        hasScreenshot: screenshot != nil)
        case .detailed:
            let window = ConversationWindow.select(conversation: current, messages: messages, window: Budgets.detailedConversationWindow, now: now)
            let reused = lastQuick?.question == question ? lastQuick?.tags : nil
            let pages = try await dependencies.materials?.detailedPages(
                question: retrieval, window: window, callStart: current.startedAt, space: context.space,
                conversationId: conversationId, reusedTags: reused, wider: wider
            )
            let workTools: [MCPServer]
            do {
                workTools = try dependencies.workTools?.servers(for: context.space) ?? []
            } catch {
                guard let usage = pages?.selectionUsage else { throw error }
                throw SelectionBilledError(usage: usage, reason: error)
            }
            let request = DetailedPromptLayout.request(
                model: detailedModel ?? context.space.detailedModel, context: context, window: window, callStart: current.startedAt,
                pages: (pages?.blocks ?? []) + mentionBlocks, pageImages: pages?.images ?? [], screenshot: screenshot?.original, question: question,
                tools: dependencies.materials == nil ? [] : AnswerTools.all, workTools: workTools
            )
            return Plan(request: request, space: context.space, selectionUsage: pages?.selectionUsage, preparedTags: pages?.tags ?? [],
                        attachmentId: screenshot?.attachmentId, hasScreenshot: screenshot != nil)
        }
    }

    /// The request was never sent. A page selection made before the failure is billed.
    private func planFailed(_ error: Error, cardId: UUID, kind: AnswerKind, startedAt: Date) async {
        let state = Self.failureState(for: (error as? SelectionBilledError)?.reason ?? error)
        release(cardId, kind)
        guard let billed = error as? SelectionBilledError, let conversationId = conversation.id else {
            update(cardId) { $0.state = state }
            return
        }
        // Billed first, then shown: a failed card means its cost is in the log.
        if let problem = await record([selectionEntry(billed.usage, conversationId: conversationId, messageId: nil, startedAt: startedAt)]) {
            costError = problem
        }
        update(cardId) {
            $0.state = state
            $0.cost = Pricing.price(of: billed.usage, model: .haiku)
        }
        // A read from a stopped answer's task fails, and the limit would show as unknown.
        await Task { await self.refreshLimit() }.value
    }

    /// A stopped answer is stopped, whatever error its cancellation surfaced as.
    private static func failureState(for error: Error) -> AnswerCard.State {
        if Task.isCancelled || error is CancellationError { return .stopped }
        switch error {
        case let refusal as ClaudeRequestRefusal: return .failed(.refused(refusal))
        case let claude as ClaudeError: return .failed(.claude(claude))
        default: return .failed(.storage(String(describing: error)))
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
        } catch {
            let state = Self.failureState(for: error)
            update(cardId) { $0.state = state }
        }
        if running.values.contains(where: { $0.card == cardId }) {
            running = running.filter { $0.value.card != cardId }
        }
        guard !usages.isEmpty, let card = cards.first(where: { $0.id == cardId }), card.state == .streaming else {
            if Task.isCancelled { update(cardId) { $0.state = .stopped } }
            // A round that finished was billed even if a later one failed.
            if let problem = await recordUsage(usages, plan: plan, messageId: nil, startedAt: startedAt) { costError = problem }
            return
        }
        switch AnswerEnding.of(stopReason: stopReason, text: PageTagParser.splitAnswer(card.text).text) {
        case .complete:
            await complete(cardId, plan: plan, usages: usages, cutShort: false, questionId: questionId, startedAt: startedAt)
        case .cutShort:
            update(cardId) { $0.isCutShort = true }
            await complete(cardId, plan: plan, usages: usages, cutShort: true, questionId: questionId, startedAt: startedAt)
        case .failed(let failure):
            // Billed first, then shown: a failed card means its cost is in the log.
            if let problem = await recordUsage(usages, plan: plan, messageId: nil, startedAt: startedAt) { costError = problem }
            update(cardId) {
                $0.state = .failed(failure)
                $0.cost = Self.totalPrice(usages, plan: plan)
            }
            await refreshLimit()
        }
    }

    private static func totalPrice(_ usages: [TokenUsage], plan: Plan) -> Money {
        let selection = plan.selectionUsage.map { Pricing.price(of: $0, model: .haiku) } ?? .zero
        return usages.reduce(selection) { $0 + Pricing.price(of: $1, model: plan.request.model) }
    }

    private func complete(_ cardId: UUID, plan: Plan, usages: [TokenUsage], cutShort: Bool, questionId: Int64?, startedAt: Date) async {
        let request = plan.request
        let total = Self.totalPrice(usages, plan: plan)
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
        if plan.hasScreenshot { screenshotShared = true }
        if kind == .quickAnswer {
            lastQuick = (card.question, split.tags)
        } else if !cutShort {
            // «Try again» on a cut answer asks the same pages again, not "Wider".
            lastDetailedQuestion = card.question
        }
        var problem: String?
        var answerId: Int64?
        do {
            answerId = try await dependencies.conversations.insertMessage(StoredMessage(
                conversationId: conversationId, kind: kind, text: split.text, startedAt: startedAt, endedAt: dependencies.now(),
                model: request.model, sources: sources, questionMessageId: questionId
            ))
        } catch {
            problem = String(describing: error)
        }
        if let answerId, let attachmentId = plan.attachmentId {
            do {
                try await dependencies.conversations.markAttachment(attachmentId, usedBy: answerId)
            } catch {
                problem = String(describing: error)
            }
        }
        // Billed whether or not the answer could be saved.
        if let failed = await recordUsage(usages, plan: plan, messageId: answerId, startedAt: startedAt,
                                          milliseconds: Int64(elapsed * 1_000)) {
            problem = problem ?? failed
        }
        // Finished means saved: the answer and what it cost are in the database.
        update(cardId) {
            $0.messageId = answerId
            $0.state = problem.map { .failed(.storage($0)) } ?? .finished
        }
        await refreshLimit()
    }

    /// Writes what an answer cost, page selection included; the first failure is returned.
    private func recordUsage(_ usages: [TokenUsage], plan: Plan, messageId: Int64?, startedAt: Date, milliseconds: Int64 = 0) async -> String? {
        guard let conversationId = conversation.id else { return nil }
        let request = plan.request
        var entries = plan.selectionUsage.map { [selectionEntry($0, conversationId: conversationId, messageId: messageId, startedAt: startedAt)] } ?? []
        entries += usages.map { usage in
            UsageEntry(conversationId: conversationId, messageId: messageId, step: request.purpose.usageStep, model: request.model.rawValue,
                       usage: usage, startedAt: startedAt, durationMilliseconds: milliseconds, price: Pricing.price(of: usage, model: request.model))
        }
        return await record(entries)
    }

    private func selectionEntry(_ usage: TokenUsage, conversationId: Int64, messageId: Int64?, startedAt: Date) -> UsageEntry {
        UsageEntry(conversationId: conversationId, messageId: messageId, step: .pageSelection, model: ClaudeModel.haiku.rawValue,
                   usage: usage, startedAt: startedAt, durationMilliseconds: 0, price: Pricing.price(of: usage, model: .haiku))
    }

    /// On its own task: a stopped answer is still billed, and the database
    /// refuses a write from a cancelled task.
    private func record(_ entries: [UsageEntry]) async -> String? {
        let usage = dependencies.usage
        return await Task {
            var problem: String?
            for entry in entries {
                do {
                    try await usage.recordUsage(entry)
                } catch {
                    problem = problem ?? String(describing: error)
                }
            }
            return problem
        }.value
    }

    private func isCurrent(_ cardId: UUID, _ kind: AnswerKind) -> Bool {
        running[kind]?.card == cardId
    }

    private func release(_ cardId: UUID, _ kind: AnswerKind) {
        if isCurrent(cardId, kind) { running[kind] = nil }
    }

    private func cancel(_ kind: AnswerKind) {
        guard let current = running.removeValue(forKey: kind) else { return }
        current.task?.cancel()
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
