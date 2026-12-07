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
    /// The microphone could not start again after a device change.
    case microphoneStopped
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
        /// The Mac plays through loudspeakers: without echo cancellation the
        /// microphone hears the other side, so it is muted while they sound.
        public let suppressesEcho: Bool
        public init(sources: [any AudioSource], speech: any SpeechProvider, utterances: any UtteranceStore, usage: any UsageRecorder,
                    suppressesEcho: Bool = false) {
            self.sources = sources
            self.speech = speech
            self.utterances = utterances
            self.usage = usage
            self.suppressesEcho = suppressesEcho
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
    private var watchdogs: [Task<Void, Never>] = []
    private var heardFrom: Set<Speaker> = []
    /// Until when the other side's sound is coming out of the loudspeakers.
    private var otherSideSoundsUntil: Duration = .zero
    /// «Stop» can run while `start()` waits; a channel that opens after it is closed again.
    private var isStopped = false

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
        if dependencies.suppressesEcho {
            DebugLog.write("recording: loudspeakers — the microphone is muted while the other side sounds")
        }
        var lastError: Error?
        for source in dependencies.sources where !isStopped {
            do {
                try await startChannel(source)
            } catch {
                lastError = error
                DebugLog.write("recording: channel \(source.channel) did not start: \(error)")
                continuation.yield(.problem(problem(for: error, channel: source.channel)))
            }
        }
        if streams.isEmpty, !isStopped, let lastError { throw lastError }
    }

    private func startChannel(_ source: any AudioSource) async throws {
        let speech = try await dependencies.speech.openStream(channel: source.channel, context: context)
        guard !isStopped else {
            await speech.finish()
            return
        }
        let audio: AsyncStream<AudioChunk>
        do {
            audio = try await source.start()
        } catch {
            // The stream is open and billed for every minute it stays open:
            // without sound to send it must be closed, not left running.
            await speech.finish()
            throw error
        }
        guard !isStopped else {
            await source.stop()
            await speech.finish()
            return
        }
        streams[source.channel] = speech
        let channel = source.channel
        let suppressesEcho = dependencies.suppressesEcho
        tasks.append(Task {
            var gate = VoiceActivityGate(channel: channel)
            var meter = ChannelMeter(channel: channel)
            for await chunk in audio {
                if meter.isFirst { await self.audioArrived(from: channel) }
                var heard = chunk
                if suppressesEcho {
                    if channel == .them, VoiceActivityGate.isVoiced(chunk.samples) {
                        await self.otherSideSounds(until: chunk.capturedAt + chunk.duration + Budgets.loudspeakerEchoTail)
                    } else if channel == .me, await self.otherSideIsSounding(at: chunk.capturedAt) {
                        // Their voice from the loudspeakers, not the user's: silence instead.
                        heard = AudioChunk(channel: channel, samples: [Int16](repeating: 0, count: chunk.samples.count), capturedAt: chunk.capturedAt)
                    }
                }
                var sent = 0
                for output in gate.process(heard) {
                    switch output {
                    case .audio(let piece):
                        sent += piece.samples.count
                        await speech.send(piece)
                    case .speechEnded: await speech.finalizePending()
                    }
                }
                meter.note(chunk, sentSamples: sent)
            }
            await self.audioEnded(from: channel)
        })
        // A source that starts without an error and then delivers nothing
        // would otherwise look like a quiet room.
        if !(source is SilentAudioSource) {
            watchdogs.append(Task {
                do {
                    try await Task.sleep(for: Budgets.audioArrivalDeadline)
                } catch {
                    return
                }
                await self.reportIfSilent(channel)
            })
        }
        tasks.append(Task {
            for await event in speech.events {
                await self.handle(event, from: channel)
            }
        })
    }

    private func otherSideSounds(until time: Duration) {
        otherSideSoundsUntil = max(otherSideSoundsUntil, time)
    }

    private func otherSideIsSounding(at time: Duration) -> Bool {
        time < otherSideSoundsUntil
    }

    private func audioArrived(from channel: Speaker) {
        heardFrom.insert(channel)
        DebugLog.write("audio \(channel): first chunk arrived")
    }

    /// A source ends its stream on «Stop», or when it gave up for good.
    private func audioEnded(from channel: Speaker) {
        guard !isStopped else { return }
        DebugLog.write("audio \(channel): the source stopped during the recording")
        if channel == .me { continuation.yield(.problem(.microphoneStopped)) }
    }

    private func reportIfSilent(_ channel: Speaker) {
        guard !heardFrom.contains(channel) else { return }
        DebugLog.write("audio \(channel): nothing arrived in \(Budgets.audioArrivalDeadline)")
        continuation.yield(.problem(.audioCapture(channel, "No sound arrives from this source.")))
    }

    private func handle(_ event: SpeechEvent, from channel: Speaker) async {
        if case .failed(let error) = event { DebugLog.write("speech \(channel): failed: \(error)") }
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
        isStopped = true
        watchdogs.forEach { $0.cancel() }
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

/// Counts what one channel delivers, for the debug log. No sound is kept.
private struct ChannelMeter {
    let channel: Speaker
    private var chunks = 0
    private var samples = 0
    private var sentSamples = 0
    private var peak = 0
    private var lastReport: Duration = .zero

    init(channel: Speaker) {
        self.channel = channel
    }

    var isFirst: Bool { chunks == 0 }

    mutating func note(_ chunk: AudioChunk, sentSamples sent: Int) {
        chunks += 1
        samples += chunk.samples.count
        sentSamples += sent
        for sample in chunk.samples { peak = max(peak, abs(Int(sample))) }
        guard chunk.capturedAt - lastReport >= Budgets.debugMeterInterval else { return }
        lastReport = chunk.capturedAt
        let level = peak > 0 ? Int(20 * log10(Double(peak) / Double(Int16.max))) : -120
        DebugLog.write("audio \(channel): \(chunks) chunks, \(samples / Budgets.audioSampleRate) s captured, \(sentSamples / Budgets.audioSampleRate) s sent to speech, loudest \(level) dBFS")
        peak = 0
    }
}
