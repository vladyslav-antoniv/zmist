import Foundation
import GRDB
import Testing
@testable import ZmistCore

struct AfterCallSummaryTests {
    private func environment(_ database: AppDatabase, provider: FakeAnswerProvider, settings: AppSettings = AppSettings()) -> AnswerEnvironment {
        AnswerEnvironment(provider: provider, usage: DatabaseUsageRecorder(database: database), ledger: DatabaseCostLedger(database: database),
                          settings: InMemorySettingsStore(settings), conversations: DatabaseConversationStore(database: database), database: database)
    }

    @Test func theSummaryIsWrittenStoredAndBilledOnRequest() async throws {
        let (database, id) = try await ExportFixture.make()
        let provider = FakeAnswerProvider([.answer("• Захист пройшов.", TokenUsage(inputTokens: 1_200, outputTokens: 40))])
        let summary = try await AfterCallSummarizer(environment: environment(database, provider: provider)).writeSummary(conversationId: id)
        #expect(summary == "• Захист пройшов.")
        #expect(provider.requests.map(\.purpose) == [.afterCallSummary])
        #expect(provider.requests.first?.model == .haiku)
        let (stored, usage) = try await database.writer.read { db in
            (try Conversation.fetchOne(db, key: id)?.afterCallSummary, try UsageEntry.filter(Column("step") == "after_call_summary").fetchAll(db))
        }
        #expect(stored == "• Захист пройшов.")
        #expect(usage.map(\.price) == [Pricing.price(of: TokenUsage(inputTokens: 1_200, outputTokens: 40), model: .haiku)])
    }

    @Test func overTheDailyLimitTheSummaryIsNotSent() async throws {
        let (database, id) = try await ExportFixture.make()
        try await DatabaseUsageRecorder(database: database).recordUsage(UsageEntry(
            conversationId: id, step: .detailedAnswer, model: "claude-sonnet-5-5", startedAt: Date(), durationMilliseconds: 1, price: .dollars(50)))
        let provider = FakeAnswerProvider([.answer("x", TokenUsage(outputTokens: 1))])
        await #expect(throws: AfterCallSummaryError.dailyLimitReached) {
            _ = try await AfterCallSummarizer(environment: environment(database, provider: provider)).writeSummary(conversationId: id)
        }
        #expect(provider.requests.isEmpty)
    }

    @Test func aSilentCallHasNothingToSummarize() async throws {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book))
        let conversation = try await DatabaseConversationStore(database: database).startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        let provider = FakeAnswerProvider([])
        await #expect(throws: AfterCallSummaryError.nothingWasSaid) {
            _ = try await AfterCallSummarizer(environment: environment(database, provider: provider)).writeSummary(conversationId: conversation.id!)
        }
        #expect(provider.requests.isEmpty)
    }

    @Test func aLongCallSendsItsNewestPartAndTheRollingSummaryForTheRest() {
        let start = Date(timeIntervalSince1970: 0)
        let messages = (0..<10).map { StoredMessage(conversationId: 1, kind: .utterance, speaker: .them, text: String(repeating: "я", count: 100),
                                                    startedAt: start.addingTimeInterval(Double($0)), endedAt: start.addingTimeInterval(Double($0))) }
        let kept = AfterCallSummarizer.newestPart(of: messages, maxCharacters: 350)
        #expect(kept.map(\.startedAt) == messages.suffix(3).map(\.startedAt))
    }
}

@MainActor
struct AfterCallModelTests {
    @Test func aSecondPressWhileTheSummaryIsBeingWrittenSendsNothing() async throws {
        let (database, id) = try await ExportFixture.make()
        let provider = FakeAnswerProvider([.answer("• Готово.", TokenUsage(inputTokens: 10, outputTokens: 5))])
        let environment = AnswerEnvironment(provider: provider, usage: DatabaseUsageRecorder(database: database),
                                            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(),
                                            conversations: DatabaseConversationStore(database: database), database: database)
        var conversation = try await DatabaseConversationStore(database: database).conversation(id: id)
        conversation.afterCallSummary = nil
        let model = AfterCallModel(conversation: conversation, otherSideLabel: "Викладач", environment: environment)
        async let first: Void = model.writeSummary()
        async let second: Void = model.writeSummary()
        _ = await (first, second)
        #expect(provider.requests.count == 1)
        #expect(model.summary == .written("• Готово."))
    }

    @Test func aSummaryWrittenBeforeIsShownWithoutARequest() async throws {
        let (database, id) = try await ExportFixture.make()
        let provider = FakeAnswerProvider([])
        let environment = AnswerEnvironment(provider: provider, usage: DatabaseUsageRecorder(database: database),
                                            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(),
                                            conversations: DatabaseConversationStore(database: database), database: database)
        let conversation = try await DatabaseConversationStore(database: database).conversation(id: id)
        let model = AfterCallModel(conversation: conversation, otherSideLabel: "Викладач", environment: environment)
        #expect(model.summary == .written("• 6 питань, на всі є відповіді."))
        #expect(provider.requests.isEmpty)
    }
}
