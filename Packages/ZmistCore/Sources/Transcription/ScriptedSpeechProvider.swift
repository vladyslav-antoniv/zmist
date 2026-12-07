import Foundation

/// Replays a written conversation as if two people were speaking: words
/// appear as guesses, then become final. For the demo mode and UI tests;
/// it ignores the audio it is sent.
public struct ScriptedSpeechProvider: SpeechProvider {
    public struct Line: Sendable {
        public let speaker: Speaker
        public let text: String
        public let pauseBefore: Duration

        public init(_ speaker: Speaker, _ text: String, pauseBefore: Duration = .seconds(2)) {
            self.speaker = speaker
            self.text = text
            self.pauseBefore = pauseBefore
        }
    }

    private let lines: [Line]
    private let time: any TimeSource
    private let wordInterval: Duration

    public init(lines: [Line], time: any TimeSource = ContinuousTimeSource(), wordInterval: Duration = .milliseconds(250)) {
        self.lines = lines
        self.time = time
        self.wordInterval = wordInterval
    }

    public func openStream(channel: Speaker, context: SpeechContext) async throws -> any SpeechStream {
        ScriptedSpeechStream(lines: lines, channel: channel, time: time, wordInterval: wordInterval)
    }
}

final class ScriptedSpeechStream: SpeechStream, @unchecked Sendable {
    let events: AsyncStream<SpeechEvent>
    private let player: Task<Void, Never>

    init(lines: [ScriptedSpeechProvider.Line], channel: Speaker, time: any TimeSource, wordInterval: Duration) {
        let (events, continuation) = AsyncStream<SpeechEvent>.makeStream()
        self.events = events
        player = Task {
            for line in lines {
                do {
                    try await time.sleep(for: line.pauseBefore)
                } catch {
                    break
                }
                let words = line.text.split(separator: " ").map(String.init)
                guard line.speaker == channel else {
                    try? await time.sleep(for: wordInterval * words.count)
                    continue
                }
                var spoken: [SpeechToken] = []
                for word in words {
                    let at = time.now()
                    spoken.append(SpeechToken(text: (spoken.isEmpty ? "" : " ") + word, start: at, end: at + wordInterval, isFinal: false))
                    continuation.yield(.tokens(final: [], provisional: spoken))
                    try? await time.sleep(for: wordInterval)
                }
                let finals = spoken.map { SpeechToken(text: $0.text, start: $0.start, end: $0.end, isFinal: true) }
                continuation.yield(.tokens(final: finals, provisional: []))
                continuation.yield(.utteranceEnded)
            }
            continuation.finish()
        }
    }

    func send(_ chunk: AudioChunk) async {}
    func finalizePending() async {}

    func finish() async {
        player.cancel()
        await player.value
    }
}

/// An audio source that delivers nothing, for the demo mode.
public final class SilentAudioSource: AudioSource, @unchecked Sendable {
    public let channel: Speaker
    private let lock = NSLock()
    private var continuation: AsyncStream<AudioChunk>.Continuation?

    public init(channel: Speaker) {
        self.channel = channel
    }

    public func start() async throws -> AsyncStream<AudioChunk> {
        let (stream, continuation) = AsyncStream<AudioChunk>.makeStream()
        lock.withLock { self.continuation = continuation }
        return stream
    }

    public func stop() async {
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }
}
