import Foundation
import GRDB
import Testing
@testable import ZmistCore

/// An audio source that plays a fixed list of chunks, then waits for stop.
final class ScriptedAudioSource: AudioSource, @unchecked Sendable {
    let channel: Speaker
    private let chunks: [AudioChunk]
    private let failure: Error?
    private let lock = NSLock()
    private var continuation: AsyncStream<AudioChunk>.Continuation?

    init(channel: Speaker, chunks: [AudioChunk] = [], failure: Error? = nil) {
        self.channel = channel
        self.chunks = chunks
        self.failure = failure
    }

    func start() async throws -> AsyncStream<AudioChunk> {
        if let failure { throw failure }
        let (stream, continuation) = AsyncStream<AudioChunk>.makeStream()
        chunks.forEach { continuation.yield($0) }
        lock.withLock { self.continuation = continuation }
        return stream
    }

    func stop() async {
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }

    /// The device went away and could not be restarted: the stream ends before «Stop».
    func giveUp() {
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }
}

@MainActor
struct RecordingSessionTests {
    private func makeDatabase() async throws -> (AppDatabase, Space) {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book))
        return (database, space)
    }

    private func controller(_ database: AppDatabase, sources: [any AudioSource], speech: any SpeechProvider) -> RecordingController {
        RecordingController(conversations: DatabaseConversationStore(database: database)) {
            RecordingSession.Dependencies(
                sources: sources, speech: speech,
                utterances: DatabaseUtteranceStore(database: database), usage: DatabaseUsageRecorder(database: database)
            )
        }
    }

    @Test func aScriptedCallLandsInTheDatabaseAndTheChat() async throws {
        let (database, space) = try await makeDatabase()
        let time = ManualTimeSource()
        let speech = ScriptedSpeechProvider(lines: [
            .init(.them, "А скільки він пропрацює?", pauseBefore: .seconds(1)),
            .init(.me, "Кілька місяців", pauseBefore: .seconds(1)),
        ], time: time, wordInterval: .milliseconds(100))
        let recording = controller(database, sources: [SilentAudioSource(channel: .them), SilentAudioSource(channel: .me)], speech: speech)
        let model = try #require(await recording.startRecording(space: space, topic: "Захист", recordOnly: false))
        for _ in 0..<200 where model.messages.count < 2 {
            time.advance(by: .milliseconds(100))
            try await Task.sleep(nanoseconds: 1_000_000)
        }
        await recording.stopRecording()

        #expect(model.messages.map(\.text) == ["А скільки він пропрацює?", "Кілька місяців"])
        #expect(model.messages.map(\.speaker) == [.them, .me])
        let conversationId = try #require(model.conversation.id)
        let stored = try await DatabaseConversationStore(database: database).messages(conversationId: conversationId)
        #expect(stored.map(\.text) == ["А скільки він пропрацює?", "Кілька місяців"])
        let ended = try await database.writer.read { db in try Conversation.fetchOne(db, key: conversationId)?.endedAt }
        #expect(ended != nil)
    }

    @Test func aChannelThatCannotStartIsAProblemAndTheOtherKeepsGoing() async throws {
        let (database, space) = try await makeDatabase()
        let recording = controller(
            database,
            sources: [ScriptedAudioSource(channel: .them, failure: AudioCaptureError.permissionMissing(.systemAudio)), SilentAudioSource(channel: .me)],
            speech: ScriptedSpeechProvider(lines: [], time: ManualTimeSource())
        )
        let model = try #require(await recording.startRecording(space: space, topic: "", recordOnly: false))
        await waitUntilOnMain { !model.problems.isEmpty }
        #expect(model.problems == [.audioCapture(.them, String(describing: AudioCaptureError.permissionMissing(.systemAudio)))])
        #expect(model.isRecording)
        await recording.stopRecording()
    }

    @Test func whenNoChannelStartsTheErrorIsShownAndNothingRecords() async throws {
        let (database, space) = try await makeDatabase()
        struct NoKey: SpeechProvider {
            func openStream(channel: Speaker, context: SpeechContext) async throws -> any SpeechStream { throw SpeechError.missingKey }
        }
        let recording = controller(database, sources: [SilentAudioSource(channel: .me)], speech: NoKey())
        let model = await recording.startRecording(space: space, topic: "", recordOnly: false)
        #expect(model == nil)
        #expect(recording.startError == String(describing: SpeechError.missingKey))
        #expect(!recording.isRecording)
    }

    @Test func aSecondStartWhileRecordingStartsNothing() async throws {
        let (database, space) = try await makeDatabase()
        let recording = controller(database, sources: [SilentAudioSource(channel: .me)], speech: ScriptedSpeechProvider(lines: [], time: ManualTimeSource()))
        let first = await recording.startRecording(space: space, topic: "a", recordOnly: false)
        let second = await recording.startRecording(space: space, topic: "b", recordOnly: false)
        #expect(first === second)
        let count = try await database.writer.read { db in try Conversation.fetchCount(db) }
        #expect(count == 1)
        await recording.stopRecording()
    }

    @Test func aRecordingCallsTheOtherSideByTheSpacesName() async throws {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book, otherSideName: "Викладач"))
        let recording = controller(database, sources: [SilentAudioSource(channel: .them)], speech: ScriptedSpeechProvider(lines: []))
        let model = try #require(await recording.startRecording(space: space, topic: "", recordOnly: true))
        #expect(model.otherSideLabel == "Викладач")
        await recording.stopRecording()
    }

    @Test func aMicrophoneThatGivesUpDuringTheCallIsShownAndTheRecordingGoesOn() async throws {
        let (database, space) = try await makeDatabase()
        let microphone = ScriptedAudioSource(channel: .me)
        let recording = controller(database, sources: [SilentAudioSource(channel: .them), microphone],
                                   speech: ScriptedSpeechProvider(lines: [], time: ManualTimeSource()))
        let model = try #require(await recording.startRecording(space: space, topic: "", recordOnly: true))
        microphone.giveUp()
        await waitUntilOnMain { model.problems.contains(.microphoneStopped) }
        #expect(model.problems.contains(.microphoneStopped))
        #expect(model.isRecording)
        await recording.stopRecording()
    }

    @Test func stoppingIsNotTakenForTheMicrophoneGivingUp() async throws {
        let (database, space) = try await makeDatabase()
        let recording = controller(database, sources: [ScriptedAudioSource(channel: .me)],
                                   speech: ScriptedSpeechProvider(lines: [], time: ManualTimeSource()))
        let model = try #require(await recording.startRecording(space: space, topic: "", recordOnly: true))
        await recording.stopRecording()
        #expect(!model.problems.contains(.microphoneStopped))
    }

    @Test func aClosedSonioxStreamIsBilledForItsWholeDuration() async throws {
        let (database, space) = try await makeDatabase()
        struct ClosingStream: SpeechStream {
            let events: AsyncStream<SpeechEvent>
            func send(_ chunk: AudioChunk) async {}
            func finalizePending() async {}
            func finish() async {}
        }
        struct OneHour: SpeechProvider {
            func openStream(channel: Speaker, context: SpeechContext) async throws -> any SpeechStream {
                let (events, continuation) = AsyncStream<SpeechEvent>.makeStream()
                continuation.yield(.streamClosed(billedDuration: .seconds(3_600)))
                continuation.finish()
                return ClosingStream(events: events)
            }
        }
        let recording = controller(database, sources: [SilentAudioSource(channel: .me)], speech: OneHour())
        _ = await recording.startRecording(space: space, topic: "", recordOnly: false)
        await recording.stopRecording()
        let entries = try await database.writer.read { db in try UsageEntry.fetchAll(db) }
        #expect(entries.map(\.step) == [.transcription])
        #expect(entries.first?.price == Money.dollars(0.12))
    }
}
