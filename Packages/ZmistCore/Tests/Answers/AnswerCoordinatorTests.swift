import Foundation
import GRDB
import Testing
@testable import ZmistCore

@MainActor
struct AnswerCoordinatorTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let quickUsage = TokenUsage(inputTokens: 900, cacheReadTokens: 0, outputTokens: 30)

    private struct Setup {
        let database: AppDatabase
        let conversation: Conversation
        let coordinator: AnswerCoordinator
        let provider: FakeAnswerProvider
        let settings: InMemorySettingsStore
    }

    private func setup(_ scripts: [FakeAnswerProvider.Script], utterances: [(Speaker, String)] = [], settings: AppSettings = AppSettings()) async throws -> Setup {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book, description: "Курсові", detailedModel: .sonnet))
        let start = self.start
        let conversation = try await database.writer.write { db in
            var conversation = Conversation(spaceId: space.id!, topic: "Захист", startedAt: start)
            try conversation.insert(db)
            for (index, (speaker, text)) in utterances.enumerated() {
                var row = StoredMessage(conversationId: conversation.id!, kind: .utterance, speaker: speaker, text: text,
                                        startedAt: start.addingTimeInterval(Double(index * 10)), endedAt: start.addingTimeInterval(Double(index * 10 + 5)))
                try row.insert(db)
            }
            return conversation
        }
        let provider = FakeAnswerProvider(scripts)
        let store = InMemorySettingsStore(settings)
        let now = start.addingTimeInterval(120)
        let coordinator = AnswerCoordinator(conversation: conversation, dependencies: AnswerDependencies(
            provider: provider, conversations: DatabaseConversationStore(database: database),
            usage: DatabaseUsageRecorder(database: database), ledger: DatabaseCostLedger(database: database),
            settings: store, context: { AnswerContext(space: space) }, now: { now }
        ))
        return Setup(database: database, conversation: conversation, coordinator: coordinator, provider: provider, settings: store)
    }

    private func waitForCards(_ coordinator: AnswerCoordinator, _ done: @escaping @MainActor ([AnswerCard]) -> Bool) async {
        await waitUntilOnMain { done(coordinator.cards) }
    }

    @Test func aQuickAnswerIsStreamedStoredAndBilled() async throws {
        let s = try await setup([.answer("Кілька місяців. ⟦f1:15⟧", quickUsage)], utterances: [(.them, "А скільки він пропрацює?")])
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey, pressedAt: start.addingTimeInterval(119)))
        await waitForCards(s.coordinator) { $0.first?.state == .finished }
        let card = try #require(s.coordinator.cards.first)
        #expect(card.text == "Кілька місяців.")
        #expect(card.sources == [PageTag(fileId: 1, pageNumber: 15)])
        #expect(card.cost == Pricing.price(of: quickUsage, model: .haiku))
        let request = try #require(s.provider.requests.first)
        #expect(request.model == .haiku)
        #expect(request.maxTokens == Budgets.quickAnswerMaxTokens)
        let (answers, usage) = try await s.database.writer.read { db in
            (try StoredMessage.filter(Column("kind") == "quick_answer").fetchAll(db), try UsageEntry.fetchAll(db))
        }
        #expect(answers.map(\.text) == ["Кілька місяців."])
        #expect(usage.map(\.step) == [.quickAnswer])
        #expect(usage.first?.messageId == answers.first?.id)
    }

    @Test func withoutAQuestionNothingIsSent() async throws {
        let s = try await setup([], utterances: [(.me, "Я розповім про живлення.")])
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey))
        #expect(s.coordinator.cards.first?.state == .failed(.noQuestion))
        #expect(s.coordinator.cards.first?.price == AnswerPrice.none)
        #expect(s.provider.requests.isEmpty)
    }

    @Test func aTypedQuestionIsStoredAndAsked() async throws {
        let s = try await setup([.answer("Так.", quickUsage)])
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .typed("Яка напруга живлення?")))
        await waitForCards(s.coordinator) { $0.first?.state == .finished }
        let typed = try await s.database.writer.read { db in try StoredMessage.filter(Column("kind") == "typed_question").fetchAll(db) }
        #expect(typed.map(\.text) == ["Яка напруга живлення?"])
        #expect(s.coordinator.cards.first?.question == "Яка напруга живлення?")
    }

    @Test func aSecondQuickPressCancelsTheFirst() async throws {
        let s = try await setup([.hang("Перша"), .answer("Друга", quickUsage)], utterances: [(.them, "Питання?")])
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey))
        await waitForCards(s.coordinator) { $0.first?.text == "Перша" }
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey))
        await waitForCards(s.coordinator) { $0.count == 2 && $0[1].state == .finished }
        #expect(s.coordinator.cards.map(\.state) == [.stopped, .finished])
        #expect(s.coordinator.cards.first?.price == .unknown)
        #expect(s.coordinator.cards.last?.price == .known(Pricing.price(of: quickUsage, model: .haiku)))
        let usage = try await s.database.writer.read { db in try UsageEntry.fetchCount(db) }
        #expect(usage == 1)
    }

    @Test func aFailedAnswerIsACardWithTheReason() async throws {
        let s = try await setup([.failure(.balanceEmpty)], utterances: [(.them, "Питання?")])
        await s.coordinator.handle(KeyPress(kind: .detailed, origin: .hotkey))
        await waitForCards(s.coordinator) { $0.first?.state == .failed(.claude(.balanceEmpty)) }
        #expect(s.coordinator.cards.first?.model == .sonnet)
        #expect(s.coordinator.cards.first?.price == .unknown)
    }

    @Test func answerWithSonnetAsksTheSameQuestionAgainOnSonnet() async throws {
        let s = try await setup([.failure(.overloaded), .answer("Близько чотирьох місяців.", quickUsage)],
                                utterances: [(.them, "А скільки він пропрацює?")])
        await s.coordinator.handle(KeyPress(kind: .detailed, origin: .hotkey, detailedModel: .opus))
        await waitForCards(s.coordinator) { $0.first?.state == .failed(.claude(.overloaded)) }
        let failed = try #require(s.coordinator.cards.first)
        await s.coordinator.handle(failed.againPress(detailedModel: .sonnet))
        await waitForCards(s.coordinator) { $0.last?.state == .finished }
        #expect(s.provider.requests.map(\.model) == [.opus, .sonnet])
        #expect(s.coordinator.cards.last?.question == "А скільки він пропрацює?")
        let rows = try await s.database.writer.read { db in try StoredMessage.fetchAll(db) }
        let question = try #require(rows.first { $0.kind == .utterance })
        #expect(!rows.contains { $0.kind == .typedQuestion })
        #expect(rows.first { $0.kind == .detailedAnswer }?.questionMessageId == question.id)
    }

    @Test func aDetailedPressWhileTheQuickAnswerStreamsLeavesTheQuickOneRunning() async throws {
        let s = try await setup([.hang("Коротко"), .answer("Докладно.", quickUsage)], utterances: [(.them, "Питання?")])
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey))
        await waitForCards(s.coordinator) { $0.first?.text == "Коротко" }
        await s.coordinator.handle(KeyPress(kind: .detailed, origin: .hotkey))
        await waitForCards(s.coordinator) { $0.count == 2 && $0[1].state == .finished }
        #expect(s.coordinator.cards.map(\.kind) == [.quick, .detailed])
        #expect(s.coordinator.cards.first?.state == .streaming)
    }

    @Test func theDetailedAnswerUsesTheSpaceModelAndNoCache() async throws {
        let s = try await setup([.answer("Висновок.", TokenUsage(inputTokens: 5_000, outputTokens: 300))], utterances: [(.them, "Чому STM32?")])
        await s.coordinator.handle(KeyPress(kind: .detailed, origin: .hotkey))
        await waitForCards(s.coordinator) { $0.first?.state == .finished }
        let request = try #require(s.provider.requests.first)
        #expect(request.model == .sonnet)
        #expect(request.allBlocks.allSatisfy { $0.cache == nil })
    }

    @Test func overTheDailyLimitNothingIsSent() async throws {
        let s = try await setup([], utterances: [(.them, "Питання?")], settings: AppSettings(dailyLimit: .dollars(1)))
        try await DatabaseUsageRecorder(database: s.database).recordUsage(UsageEntry(
            step: .transcription, model: "stt-rt-v6", startedAt: start.addingTimeInterval(60), durationMilliseconds: 1, price: .dollars(1)
        ))
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey))
        #expect(s.coordinator.cards.first?.state == .failed(.dailyLimitReached))
        #expect(s.provider.requests.isEmpty)
    }
}

struct PromptLayoutTests {
    private let space = Space(id: 1, name: "s", icon: .book, description: "Курсові", aboutMe: "Студент")
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func context() -> AnswerContext {
        AnswerContext(space: space, pageMaps: [.text("p. 13 · block diagram", weight: .counted(20))],
                      readsInFull: [.text("⟦f1:13⟧ text", weight: .counted(30_000))],
                      conversationMaterials: [.text("⟦f9:1⟧ slides", weight: .counted(2_000))])
    }

    private func systemJSON(_ request: ClaudeRequest) throws -> Data {
        let body = try ClaudeRequestEncoder.body(for: request, stream: true)
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        return try JSONSerialization.data(withJSONObject: [object["model"] as Any, object["system"] as Any], options: [.sortedKeys])
    }

    @Test func quickAndSelectionShareAByteIdenticalPrefix() throws {
        let window = ConversationWindow(summary: "Раніше", utterances: [])
        let quick = HaikuPromptLayout.request(purpose: .quickAnswer, context: context(), window: window, callStart: start, task: Prompts.quickTask(question: "?"))
        let selection = HaikuPromptLayout.request(purpose: .pageSelection, context: context(), window: window, callStart: start, task: Prompts.selectionTask(question: "?"))
        let warm = HaikuPromptLayout.warmRequest(context: context())
        #expect(try systemJSON(quick) == systemJSON(selection))
        #expect(try systemJSON(quick) == systemJSON(warm))
        #expect(quick.system.filter { $0.cache != nil }.count == 2)
    }

    @Test func theTaskGoesLastAfterTheBreakpoints() {
        let request = HaikuPromptLayout.request(purpose: .quickAnswer, context: context(), window: ConversationWindow(summary: "", utterances: []),
                                                callStart: start, task: "TASK")
        #expect(request.messages.last?.content.last == .text("TASK"))
        #expect(request.messages.allSatisfy { $0.content.allSatisfy { $0.cache == nil } })
    }
}

struct ConversationWindowTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func utterance(_ minute: Double, _ speaker: Speaker = .them) -> StoredMessage {
        StoredMessage(conversationId: 1, kind: .utterance, speaker: speaker, text: "\(Int(minute))",
                      startedAt: start.addingTimeInterval(minute * 60 - 5), endedAt: start.addingTimeInterval(minute * 60))
    }

    @Test func everythingTheSummaryDoesNotCoverIsSentVerbatim() {
        let conversation = Conversation(spaceId: 1, startedAt: start, rollingSummary: "s", summaryCoversUntil: start.addingTimeInterval(10 * 60))
        let now = start.addingTimeInterval(20 * 60)
        let window = ConversationWindow.select(conversation: conversation, messages: [9, 11, 14, 16, 19].map { utterance($0) },
                                               window: Budgets.quickConversationWindow, now: now)
        #expect(window.utterances.map(\.text) == ["11", "14", "16", "19"])
    }

    @Test func withoutASummaryTheWindowGoesBackOneIntervalAtMost() {
        let conversation = Conversation(spaceId: 1, startedAt: start)
        let now = start.addingTimeInterval(60 * 60)
        let window = ConversationWindow.select(conversation: conversation, messages: [10, 44, 46, 58].map { utterance($0) },
                                               window: Budgets.quickConversationWindow, now: now)
        #expect(window.utterances.map(\.text) == ["46", "58"])
    }

    @Test func theQuestionIsTheOtherSidesLastUtterance() {
        #expect(ConversationWindow.lastQuestion(in: [utterance(1), utterance(2, .me)])?.text == "1")
    }
}

struct PageTagParserTests {
    @Test func tagsAreCutFromTheAnswerAndKeptInOrderOnce() {
        let split = PageTagParser.splitAnswer("За розрахунком — кілька місяців. ⟦f1:15⟧⟦f2:4⟧⟦f1:15⟧")
        #expect(split.text == "За розрахунком — кілька місяців.")
        #expect(split.tags == [PageTag(fileId: 1, pageNumber: 15), PageTag(fileId: 2, pageNumber: 4)])
    }

    @Test func selectionOutputIsReadLoosely() {
        #expect(PageTagParser.parseList("f1:12, f1:15,f2:4.") == [PageTag(fileId: 1, pageNumber: 12), PageTag(fileId: 1, pageNumber: 15), PageTag(fileId: 2, pageNumber: 4)])
    }
}
