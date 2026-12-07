import Foundation
import GRDB
import Testing
@testable import ZmistCore

/// Rows of 1.0 spec §6.3 «Edge cases» that live in recording.
@MainActor
struct EdgeCaseTests {
    private func recording(_ database: AppDatabase, lines: [ScriptedSpeechProvider.Line], settings: InMemorySettingsStore = InMemorySettingsStore())
        -> (RecordingController, ManualTimeSource) {
        let time = ManualTimeSource()
        let speech = ScriptedSpeechProvider(lines: lines, time: time, wordInterval: .milliseconds(100))
        let environment = AnswerEnvironment(provider: FakeAnswerProvider([]), usage: DatabaseUsageRecorder(database: database),
                                            ledger: DatabaseCostLedger(database: database), settings: settings,
                                            conversations: DatabaseConversationStore(database: database), database: database)
        let controller = RecordingController(conversations: DatabaseConversationStore(database: database), answers: environment) {
            RecordingSession.Dependencies(sources: [SilentAudioSource(channel: .them), SilentAudioSource(channel: .me)], speech: speech,
                                          utterances: DatabaseUtteranceStore(database: database), usage: DatabaseUsageRecorder(database: database))
        }
        return (controller, time)
    }

    private func space(_ database: AppDatabase) async throws -> Space {
        try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book))
    }

    private func play(_ time: ManualTimeSource, until done: @MainActor () -> Bool) async throws {
        for _ in 0..<300 where !done() {
            time.advance(by: .milliseconds(100))
            try await Task.sleep(nanoseconds: 1_000_000)
        }
    }

    @Test func thirtySecondsWithoutTheOtherSideShowsTheHint() async throws {
        let database = try AppDatabase.inMemory()
        let (controller, _) = recording(database, lines: [])
        let model = try #require(await controller.startRecording(space: try await space(database), topic: "", recordOnly: true))
        model.checkOtherSide(now: model.conversation.startedAt.addingTimeInterval(29))
        #expect(!model.problems.contains(.otherSideSilent))
        model.checkOtherSide(now: model.conversation.startedAt.addingTimeInterval(31))
        #expect(model.problems.contains(.otherSideSilent))
        await controller.stopRecording()
    }

    @Test func theHintGoesAwayAndStaysAwayOnceTheOtherSideSpeaks() async throws {
        let database = try AppDatabase.inMemory()
        let (controller, time) = recording(database, lines: [.init(.them, "Почнімо захист.", pauseBefore: .seconds(1))])
        let model = try #require(await controller.startRecording(space: try await space(database), topic: "", recordOnly: true))
        model.checkOtherSide(now: model.conversation.startedAt.addingTimeInterval(31))
        #expect(model.problems.contains(.otherSideSilent))
        try await play(time) { !model.messages.isEmpty }
        #expect(!model.problems.contains(.otherSideSilent))
        model.checkOtherSide(now: model.conversation.startedAt.addingTimeInterval(120))
        #expect(!model.problems.contains(.otherSideSilent))
        await controller.stopRecording()
    }

    @Test func theOtherSidesWordsComingBackThroughTheMicrophoneAreAnEcho() async throws {
        let database = try AppDatabase.inMemory()
        let (controller, time) = recording(database, lines: [
            .init(.them, "А скільки він пропрацює без заряджання?", pauseBefore: .seconds(1)),
            .init(.me, "скільки він пропрацює без заряджання", pauseBefore: .milliseconds(200)),
        ])
        let model = try #require(await controller.startRecording(space: try await space(database), topic: "", recordOnly: true))
        try await play(time) { model.messages.count == 2 }
        #expect(model.problems.contains(.echo))
        await controller.stopRecording()
    }

    @Test func aReplyIsNotAnEcho() {
        let start = Date()
        let theirs = StoredMessage(conversationId: 1, kind: .utterance, speaker: .them, text: "А скільки він пропрацює без заряджання?",
                                   startedAt: start, endedAt: start)
        let reply = StoredMessage(conversationId: 1, kind: .utterance, speaker: .me, text: "Близько чотирьох місяців, бо мікроконтролер спить.",
                                  startedAt: start.addingTimeInterval(2), endedAt: start.addingTimeInterval(3))
        let late = StoredMessage(conversationId: 1, kind: .utterance, speaker: .me, text: "скільки він пропрацює без заряджання",
                                 startedAt: start.addingTimeInterval(30), endedAt: start.addingTimeInterval(31))
        let short = StoredMessage(conversationId: 1, kind: .utterance, speaker: .me, text: "Так, так", startedAt: start, endedAt: start)
        #expect(!EchoDetector.isEcho(reply, among: [theirs]))
        #expect(!EchoDetector.isEcho(late, among: [theirs]))
        #expect(!EchoDetector.isEcho(short, among: [StoredMessage(conversationId: 1, kind: .utterance, speaker: .them, text: "Так, так",
                                                                   startedAt: start, endedAt: start)]))
    }

    @Test func theShareAWindowReminderShowsAtTheFirstRecordingOnly() async throws {
        let database = try AppDatabase.inMemory()
        let settings = InMemorySettingsStore()
        let (first, _) = recording(database, lines: [], settings: settings)
        let model = try #require(await first.startRecording(space: try await space(database), topic: "", recordOnly: true))
        #expect(model.problems.contains(.shareAWindow))
        await first.stopRecording()
        let (second, _) = recording(database, lines: [], settings: settings)
        let next = try #require(await second.startRecording(space: try await space(database), topic: "", recordOnly: true))
        #expect(!next.problems.contains(.shareAWindow))
        await second.stopRecording()
    }

    @Test func aConversationLeftOpenByACrashIsFoundAndClosedAtItsLastLine() async throws {
        let database = try AppDatabase.inMemory()
        let spaceId = try await space(database).id!
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let store = DatabaseConversationStore(database: database)
        let crashed = try await store.startConversation(spaceId: spaceId, topic: "Захист", at: start, recordOnly: false)
        _ = try await store.insertMessage(StoredMessage(conversationId: crashed.id!, kind: .utterance, speaker: .them, text: "Так.",
                                                        startedAt: start.addingTimeInterval(60), endedAt: start.addingTimeInterval(62)))
        let closed = try await store.startConversation(spaceId: spaceId, topic: "Інша", at: start, recordOnly: false)
        try await store.endConversation(id: closed.id!, at: start.addingTimeInterval(10))
        let unfinished = UnfinishedConversations(database: database)
        #expect(try await unfinished.list().map(\.id) == [crashed.id])
        #expect(try await unfinished.list(excluding: crashed.id).isEmpty)
        try await unfinished.close(crashed.id!)
        #expect(try await store.conversation(id: crashed.id!).endedAt == start.addingTimeInterval(62))
        #expect(try await unfinished.list().isEmpty)
    }
}

struct FileStillPreparingTests {
    @Test func aFileDroppedMidCallIsReadAsRawTextWhileItIsStillPreparing() {
        var file = Material(owner: .conversation(1), name: "Вимоги.pdf", format: .pdf, sha256: "h", byteCount: 1, storedPath: "p",
                            mode: .searched, status: .processing)
        file.id = 7
        let page = Page(fileId: 7, number: 2, text: "Поля 2 см, шрифт 14.")
        let loaded = MaterialContext.Loaded(spaceFiles: [], conversationFiles: [file], pages: [7: [page]], maps: [:])
        let context = MaterialContext.context(space: Space(name: "s", icon: .book), loaded: loaded)
        let texts = context.conversationMaterials.compactMap { block -> String? in
            if case .text(let text, _, _) = block { return text }
            return nil
        }
        #expect(texts.count == 1)
        #expect(texts.first?.contains("⟦f7:2⟧") == true)
        #expect(texts.first?.contains("Поля 2 см") == true)
    }
}
