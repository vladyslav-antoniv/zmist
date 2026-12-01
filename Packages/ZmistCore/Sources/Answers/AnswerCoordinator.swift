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
    public let now: @Sendable () -> Date
    public let calendar: Calendar

    public init(
        provider: any AnswerProvider, conversations: any ConversationStore, usage: any UsageRecorder,
        ledger: any CostLedger, settings: any SettingsStore, context: @escaping @Sendable () async throws -> AnswerContext,
        now: @escaping @Sendable () -> Date = { Date() }, calendar: Calendar = .current
    ) {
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

    public init(conversation: Conversation, dependencies: AnswerDependencies) {
        self.conversation = conversation
        self.dependencies = dependencies
    }

    /// The only way an answer request comes to exist.
    public func handle(_ press: KeyPress, screenshot: PendingImage? = nil) async {
        cancel(press.kind)
        await refreshLimit()
        let model = await answerModel(for: press.kind)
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
            case .hotkey:
                guard let last = ConversationWindow.lastQuestion(in: messages) else {
                    append(failedCard(press, model: model, question: "", failure: .noQuestion))
                    return
                }
                question = last.text
                questionId = last.id
            }
            let context = try await dependencies.context()
            let request = makeRequest(press.kind, question: question, messages: messages, context: context, screenshot: screenshot)
            let card = AnswerCard(id: UUID(), createdAt: press.pressedAt, kind: press.kind, model: request.model,
                                  question: question, text: "", sources: [], citations: [], state: .streaming)
            append(card)
            let task = Task { [weak self] in
                guard let self else { return }
                await self.run(request, cardId: card.id, questionId: questionId, startedAt: press.pressedAt)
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
        let today = DailyLimit.today(dependencies.now(), calendar: dependencies.calendar)
        do {
            let settings = try dependencies.settings.loadSettings()
            let spent = try await dependencies.ledger.spent(from: today.start, to: today.end)
            limitState = DailyLimit.state(spent: spent, settings: settings, today: today.start, calendar: dependencies.calendar)
            spentToday = spent
            limitToday = DailyLimit.effectiveLimit(settings, today: today.start, calendar: dependencies.calendar)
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

    private func makeRequest(_ kind: AnswerKind, question: String, messages: [StoredMessage], context: AnswerContext, screenshot: PendingImage?) -> ClaudeRequest {
        let now = dependencies.now()
        switch kind {
        case .quick:
            let window = ConversationWindow.select(conversation: conversation, messages: messages, window: Budgets.quickConversationWindow, now: now)
            return HaikuPromptLayout.request(purpose: .quickAnswer, context: context, window: window, callStart: conversation.startedAt,
                                             screenshot: screenshot?.reduced, task: Prompts.quickTask(question: question))
        case .detailed:
            let window = ConversationWindow.select(conversation: conversation, messages: messages, window: Budgets.detailedConversationWindow, now: now)
            return DetailedPromptLayout.request(model: context.space.detailedModel, context: context, window: window,
                                                callStart: conversation.startedAt, screenshot: screenshot?.original, question: question)
        }
    }

    private func run(_ request: ClaudeRequest, cardId: UUID, questionId: Int64?, startedAt: Date) async {
        var finished: (usage: TokenUsage, stop: String)?
        do {
            for try await event in dependencies.provider.streamAnswer(request) {
                switch event {
                case .text(let piece): update(cardId) { $0.text += piece }
                case .citation(let citation): update(cardId) { $0.citations.append(citation) }
                case .finished(let stop, let usage, _): finished = (usage, stop)
                }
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
        guard let finished else {
            if Task.isCancelled { update(cardId) { $0.state = .stopped } }
            return
        }
        await complete(cardId, request: request, usage: finished.usage, questionId: questionId, startedAt: startedAt)
    }

    private func complete(_ cardId: UUID, request: ClaudeRequest, usage: TokenUsage, questionId: Int64?, startedAt: Date) async {
        let price = Pricing.price(of: usage, model: request.model)
        let elapsed = dependencies.now().timeIntervalSince(startedAt)
        guard let card = cards.first(where: { $0.id == cardId }), let conversationId = conversation.id else { return }
        let split = PageTagParser.splitAnswer(card.text)
        let kind: MessageKind = request.purpose == .quickAnswer ? .quickAnswer : .detailedAnswer
        update(cardId) {
            $0.text = split.text
            $0.sources = split.tags
            $0.state = .finished
            $0.elapsed = .milliseconds(Int64(elapsed * 1_000))
            $0.cost = price
        }
        do {
            let answerId = try await dependencies.conversations.insertMessage(StoredMessage(
                conversationId: conversationId, kind: kind, text: split.text, startedAt: startedAt, endedAt: dependencies.now(),
                model: request.model, sources: split.tags, questionMessageId: questionId
            ))
            try await dependencies.usage.recordUsage(UsageEntry(
                conversationId: conversationId, messageId: answerId, step: request.purpose.usageStep, model: request.model.rawValue,
                usage: usage, startedAt: startedAt, durationMilliseconds: Int64(elapsed * 1_000), price: price
            ))
        } catch {
            update(cardId) { $0.state = .failed(.storage(String(describing: error))) }
        }
        await refreshLimit()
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
