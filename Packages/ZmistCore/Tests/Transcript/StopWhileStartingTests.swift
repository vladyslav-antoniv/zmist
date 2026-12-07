import Foundation
import GRDB
import Testing
@testable import ZmistCore

/// Speech whose streams open only when the test lets them, if gated, and
/// that remembers which streams were finished.
final class GatedSpeechProvider: SpeechProvider, @unchecked Sendable {
    let gate = ManualTimeSource()
    let finished = EventLog<Speaker>()
    private let gated: Bool

    init(gated: Bool) {
        self.gated = gated
    }

    func openStream(channel: Speaker, context: SpeechContext) async throws -> any SpeechStream {
        if gated { try await gate.sleep(for: .seconds(1)) }
        let (events, continuation) = AsyncStream<SpeechEvent>.makeStream()
        return Stream(channel: channel, events: events, continuation: continuation, finished: finished)
    }

    struct Stream: SpeechStream {
        let channel: Speaker
        let events: AsyncStream<SpeechEvent>
        let continuation: AsyncStream<SpeechEvent>.Continuation
        let finished: EventLog<Speaker>

        func send(_ chunk: AudioChunk) async {}
        func finalizePending() async {}
        func finish() async {
            finished.append(channel)
            continuation.finish()
        }
    }
}

/// An audio source that starts only when the test lets it, if gated, and
/// says whether it is still capturing.
final class GatedAudioSource: AudioSource, @unchecked Sendable {
    let channel: Speaker
    let gate = ManualTimeSource()
    private let gated: Bool
    private let lock = NSLock()
    private var continuation: AsyncStream<AudioChunk>.Continuation?
    private var starts = 0

    init(channel: Speaker, gated: Bool) {
        self.channel = channel
        self.gated = gated
    }

    var isCapturing: Bool { lock.withLock { continuation != nil } }
    var startCount: Int { lock.withLock { starts } }

    func start() async throws -> AsyncStream<AudioChunk> {
        lock.withLock { starts += 1 }
        if gated { try await gate.sleep(for: .seconds(1)) }
        let (stream, continuation) = AsyncStream<AudioChunk>.makeStream()
        lock.withLock { self.continuation = continuation }
        return stream
    }

    func stop() async {
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }
}

struct StopWhileStartingTests {
    private func session(_ source: GatedAudioSource, _ speech: GatedSpeechProvider) throws -> RecordingSession {
        let database = try AppDatabase.inMemory()
        return RecordingSession(
            dependencies: .init(sources: [source], speech: speech, utterances: DatabaseUtteranceStore(database: database),
                                usage: DatabaseUsageRecorder(database: database)),
            conversationId: 1, recordingStart: Date(), context: SpeechContext(terms: [], topic: "", description: "")
        )
    }

    @Test func aStopWhileTheSpeechStreamOpensClosesItAndStartsNoSound() async throws {
        let speech = GatedSpeechProvider(gated: true)
        let source = GatedAudioSource(channel: .me, gated: false)
        let session = try session(source, speech)
        let starting = Task { try await session.start() }
        await waitUntil { speech.gate.sleeperCount == 1 }
        await session.stop()
        speech.gate.advance(by: .seconds(1))
        try await starting.value
        #expect(speech.finished.all == [.me])
        #expect(source.startCount == 0)
        #expect(!source.isCapturing)
    }

    @Test func aStopWhileTheSoundStartsStopsTheSoundAndClosesTheStream() async throws {
        let speech = GatedSpeechProvider(gated: false)
        let source = GatedAudioSource(channel: .me, gated: true)
        let session = try session(source, speech)
        let starting = Task { try await session.start() }
        await waitUntil { source.gate.sleeperCount == 1 }
        await session.stop()
        source.gate.advance(by: .seconds(1))
        try await starting.value
        #expect(speech.finished.all == [.me])
        #expect(!source.isCapturing)
    }

    @MainActor
    @Test func aStopPressedWhileStartingWaitsForTheStartThenStops() async throws {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Навчання", icon: .book))
        let speech = GatedSpeechProvider(gated: true)
        let source = GatedAudioSource(channel: .me, gated: false)
        let recording = RecordingController(conversations: DatabaseConversationStore(database: database)) {
            RecordingSession.Dependencies(sources: [source], speech: speech, utterances: DatabaseUtteranceStore(database: database),
                                          usage: DatabaseUsageRecorder(database: database))
        }
        let order = EventLog<String>()
        let starting = Task { @MainActor in
            _ = await recording.startRecording(space: space, topic: "", recordOnly: true)
            order.append("started")
        }
        await waitUntil { speech.gate.sleeperCount == 1 }
        let stopping = Task { @MainActor in
            await recording.stopRecording()
            order.append("stopped")
        }
        try await Task.sleep(nanoseconds: 20_000_000)
        speech.gate.advance(by: .seconds(1))
        await starting.value
        await stopping.value
        #expect(order.all == ["started", "stopped"])
        #expect(!recording.isRecording)
        #expect(speech.finished.all == [.me])
        #expect(!source.isCapturing)
        let ended = try await database.writer.read { db in try Conversation.fetchOne(db)?.endedAt }
        #expect(ended != nil)
    }
}
