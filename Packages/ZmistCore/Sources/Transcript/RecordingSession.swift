import Foundation

/// What the chat hears from a running recording.
public enum RecordingUpdate: Sendable, Equatable {
    case live(LiveUtterance?, channel: Speaker)
    /// A final utterance; `replacesLast` when a neighbor was merged into it.
    case stored(StoredMessage, replacesLast: Bool)
    case problem(RecordingProblem)
    case problemSolved(RecordingProblem)
}

/// One banner per problem; the recording goes on (1.0 spec §6.1 screen 11).
public enum RecordingProblem: Sendable, Equatable, Hashable {
    case transcriptionReconnecting(Speaker)
    case transcription(SpeechError)
    case audioLost(Speaker)
    case storage(String)
    case audioCapture(Speaker, String)
    /// The cache warm-up or the rolling summary failed; answers still work.
    case backgroundRequest(String)
    case screenshot(String)
    /// A material picked before the call could not join it.
    case materialNotAdded(name: String, reason: String)
    /// Recording has heard nothing from the other side yet (§6.3).
    case otherSideSilent
    /// The other side's words come back through the microphone: no headphones (§6.3).
    case echo
    /// Once, at the first recording: share a window, not the screen (§1.2, §6.3).
    case shareAWindow
}

/// Runs one recording: two channels → gate → speech → utterances → database.
///
/// ```
///  AudioSource ─▶ VoiceActivityGate ─▶ SpeechStream ─▶ events ─▶ UtteranceAssembler ─▶ TranscriptRecorder
/// ```
public actor RecordingSession {
    public struct Dependencies: Sendable {
        public let sources: [any AudioSource]
        public let speech: any SpeechProvider
        public let utterances: any UtteranceStore
        public let usage: any UsageRecorder
        public init(sources: [any AudioSource], speech: any SpeechProvider, utterances: any UtteranceStore, usage: any UsageRecorder) {
            self.sources = sources
            self.speech = speech
            self.utterances = utterances
            self.usage = usage
        }
    }

    public nonisolated let updates: AsyncStream<RecordingUpdate>
    private let continuation: AsyncStream<RecordingUpdate>.Continuation
    private let dependencies: Dependencies
    private let conversationId: Int64
    private let recordingStart: Date
    private let context: SpeechContext
    private var assembler: UtteranceAssembler
    private var recorder: TranscriptRecorder?
    private var streams: [Speaker: any SpeechStream] = [:]
    private var tasks: [Task<Void, Never>] = []

    public init(dependencies: Dependencies, conversationId: Int64, recordingStart: Date, context: SpeechContext) {
        let (updates, continuation) = AsyncStream<RecordingUpdate>.makeStream()
        self.updates = updates
        self.continuation = continuation
        self.dependencies = dependencies
        self.conversationId = conversationId
        self.recordingStart = recordingStart
        self.context = context
        self.assembler = UtteranceAssembler(recordingStart: recordingStart)
    }

    /// Starts every channel. A channel that cannot start is a problem shown
    /// in the chat; the other channel keeps going. Throws only when none starts.
    public func start() async throws {
        let continuation = self.continuation
        recorder = TranscriptRecorder(
            store: dependencies.utterances, conversationId: conversationId, recordingStart: recordingStart,
            reportFailure: { continuation.yield(.problem(.storage(String(describing: $0)))) }
        )
        var lastError: Error?
        for source in dependencies.sources {
            do {
                try await startChannel(source)
            } catch {
                lastError = error
                continuation.yield(.problem(problem(for: error, channel: source.channel)))
            }
        }
        if streams.isEmpty, let lastError { throw lastError }
    }

    private func startChannel(_ source: any AudioSource) async throws {
        let speech = try await dependencies.speech.openStream(channel: source.channel, context: context)
        let audio = try await source.start()
        streams[source.channel] = speech
        let channel = source.channel
        tasks.append(Task {
            var gate = VoiceActivityGate(channel: channel)
            for await chunk in audio {
                for output in gate.process(chunk) {
                    switch output {
                    case .audio(let piece): await speech.send(piece)
                    case .speechEnded: await speech.finalizePending()
                    }
                }
            }
        })
        tasks.append(Task {
            for await event in speech.events {
                await self.handle(event, from: channel)
            }
        })
    }

    private func handle(_ event: SpeechEvent, from channel: Speaker) async {
        switch event {
        case .reconnecting:
            continuation.yield(.problem(.transcriptionReconnecting(channel)))
        case .reconnected:
            continuation.yield(.problemSolved(.transcriptionReconnecting(channel)))
        case .failed(let error):
            continuation.yield(.problem(.transcription(error)))
        case .audioLost:
            continuation.yield(.problem(.audioLost(channel)))
        case .streamClosed(let billed):
            await recordTranscriptionUsage(billed)
        case .tokens, .utteranceEnded:
            break
        }
        for output in assembler.handle(event, from: channel) {
            await apply(output)
        }
    }

    private func apply(_ output: UtteranceAssembler.Output) async {
        switch output {
        case .live(let line, let channel):
            continuation.yield(.live(line, channel: channel))
        case .insert(let utterance), .extendLast(let utterance):
            await recorder?.record(output)
            let message = StoredMessage(
                conversationId: conversationId, kind: .utterance, speaker: utterance.speaker, text: utterance.text,
                startedAt: recordingStart.addingTimeInterval(utterance.start.seconds),
                endedAt: recordingStart.addingTimeInterval(utterance.end.seconds)
            )
            let replacesLast: Bool
            if case .extendLast = output { replacesLast = true } else { replacesLast = false }
            continuation.yield(.stored(message, replacesLast: replacesLast))
        }
    }

    private func recordTranscriptionUsage(_ billed: Duration) async {
        let milliseconds = billed.milliseconds
        let entry = UsageEntry(
            conversationId: conversationId, step: .transcription, model: SonioxEndpoints.realtimeModel,
            audioMilliseconds: milliseconds, startedAt: Date(), durationMilliseconds: milliseconds,
            price: Pricing.transcriptionPrice(streamMilliseconds: milliseconds)
        )
        do {
            try await dependencies.usage.recordUsage(entry)
        } catch {
            continuation.yield(.problem(.storage(String(describing: error))))
        }
    }

    /// Stops capture, waits for the last words, stores the open utterances.
    public func stop() async {
        for source in dependencies.sources { await source.stop() }
        for stream in streams.values { await stream.finish() }
        for task in tasks { await task.value }
        for output in assembler.closeAll() { await apply(output) }
        continuation.finish()
    }

    private func problem(for error: Error, channel: Speaker) -> RecordingProblem {
        if let speech = error as? SpeechError { return .transcription(speech) }
        return .audioCapture(channel, String(describing: error))
    }
}
