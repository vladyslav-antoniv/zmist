import Foundation
import Testing
@testable import ZmistCore

/// What the floating panel shows over a presentation (screen 10).
@MainActor
struct FloatingLinesTests {
    private let question = "Яке живлення у цієї схеми?"

    private func model(answering scripts: [FakeAnswerProvider.Script]) async throws -> ConversationModel {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book))
        let store = DatabaseConversationStore(database: database)
        let conversation = try await store.startConversation(spaceId: space.id!, topic: "", at: Date(), recordOnly: false)
        _ = try await store.insertMessage(StoredMessage(conversationId: conversation.id!, kind: .utterance, speaker: .them,
                                                        text: question, startedAt: Date(), endedAt: Date()))
        let model = ConversationModel(conversation: conversation, store: store, otherSideLabel: "Them")
        model.answers = AnswerCoordinator(conversation: conversation, dependencies: AnswerDependencies(
            provider: FakeAnswerProvider(scripts), conversations: store, usage: DatabaseUsageRecorder(database: database),
            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(), context: { AnswerContext(space: space) }
        ))
        await model.loadHistory()
        return model
    }

    /// Presses the quick key and waits until the card holds `streamed`.
    private func ask(_ model: ConversationModel, until streamed: String) async {
        await model.askFromHotkey(.quick)
        await waitUntilOnMain { model.answers?.cards.first?.text == streamed }
    }

    @Test func withoutAnswersTheQuestionIsShownAndThereIsNoTextToSay() async throws {
        let model = try await model(answering: [])
        #expect(model.floatingLines.question == question)
        #expect(model.floatingLines.answer == nil)
    }

    @Test func untilTheSayPartIsWrittenTheMainPartIsShownWithoutTags() async throws {
        let streamed = "Живлення від мережі 12 В. ⟦f1:2⟧\nSA"
        let model = try await model(answering: [.hang(streamed)])
        await ask(model, until: streamed)
        #expect(model.floatingLines.answer == "Живлення від мережі 12 В.")
        #expect(model.floatingLines.question == question)
        model.answers?.stopAll()
    }

    @Test func whileStreamingOnceTheSayPartIsWrittenOnlyItIsShownWithoutTags() async throws {
        let streamed = "Живлення від мережі 12 В. ⟦f1:2⟧\n**SAY:** Схема живиться від дванадцяти вольт. ⟦f1:"
        let model = try await model(answering: [.hang(streamed)])
        await ask(model, until: streamed)
        #expect(model.floatingLines.answer == "Схема живиться від дванадцяти вольт.")
        model.answers?.stopAll()
    }

    @Test func aFinishedAnswerShowsItsSayPart() async throws {
        let model = try await model(answering: [.answer("Живлення 12 В. ⟦f1:2⟧\nSAY: Дванадцять вольт.", TokenUsage(inputTokens: 1))])
        await model.askFromHotkey(.quick)
        await waitUntilOnMain { model.answers?.cards.first?.state == .finished }
        #expect(model.floatingLines.answer == "Дванадцять вольт.")
    }
}
