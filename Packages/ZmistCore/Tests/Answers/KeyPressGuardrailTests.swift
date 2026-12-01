import Foundation
import Testing
@testable import ZmistCore

@MainActor
struct KeyPressGuardrailTests {
    private func runScriptedCall(recordOnly: Bool, materials: Bool) async throws -> (FakeAnswerProvider, ConversationModel) {
        let database = try AppDatabase.inMemory()
        // The stored pre-generation switch is on: no spec lets it generate anything yet.
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book, pregenerate: true))
        let provider = FakeAnswerProvider([.answer("warm", TokenUsage(cacheWrite1hTokens: 3_000))])
        let conversations = DatabaseConversationStore(database: database)
        let bigMaterial = ContentBlock.text("⟦f1:1⟧ …", weight: .counted(3_000))
        let environment = AnswerEnvironment(
            provider: provider, usage: DatabaseUsageRecorder(database: database), ledger: DatabaseCostLedger(database: database),
            settings: InMemorySettingsStore(), conversations: conversations, database: database,
            context: { space, _ in AnswerContext(space: space, readsInFull: materials ? [bigMaterial] : []) }
        )
        let time = ManualTimeSource()
        let speech = ScriptedSpeechProvider(lines: [
            .init(.them, "А скільки він пропрацює без заряджання?", pauseBefore: .seconds(1)),
            .init(.them, "І чому саме STM32?", pauseBefore: .seconds(3)),
        ], time: time, wordInterval: .milliseconds(100))
        let controller = RecordingController(conversations: conversations, answers: environment) {
            RecordingSession.Dependencies(sources: [SilentAudioSource(channel: .them)], speech: speech,
                                          utterances: DatabaseUtteranceStore(database: database), usage: DatabaseUsageRecorder(database: database))
        }
        let model = try #require(await controller.startRecording(space: space, topic: "", recordOnly: recordOnly))
        for _ in 0..<300 where model.messages.count < 2 {
            time.advance(by: .milliseconds(100))
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        await controller.stopRecording()
        #expect(model.messages.count == 2)
        return (provider, model)
    }

    @Test func aWholeCallWithQuestionsSendsNoAnswerRequestWithoutAKeyPress() async throws {
        let (provider, _) = try await runScriptedCall(recordOnly: false, materials: true)
        let answers = provider.requests.filter { [.quickAnswer, .detailedAnswer, .pageSelection].contains($0.purpose) }
        #expect(answers.isEmpty)
        // The one automatic request the spec allows at the start: the warm-up.
        #expect(provider.requests.map(\.purpose) == [.cacheWarm])
    }

    @Test func recordOnlySendsNothingAtAll() async throws {
        let (provider, _) = try await runScriptedCall(recordOnly: true, materials: true)
        #expect(provider.requests.isEmpty)
    }

    @Test func aPrefixTooSmallToCacheIsNotWarmed() async throws {
        let (provider, _) = try await runScriptedCall(recordOnly: false, materials: false)
        #expect(provider.requests.isEmpty)
    }
}
