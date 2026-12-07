import Foundation

/// Every message sent on one Soniox stream, numbered from 1, kept until the
/// server is known to have it. Soniox's reconnect says how many messages it
/// got (`last_request`); a pong says it has everything sent before its ping.
///
/// Audio is also kept until Soniox has turned it into final words, so a new
/// stream can be fed the audio of an unfinished utterance. At most
/// `Budgets.sonioxResendBuffer` of audio is kept; older audio is dropped and
/// counted in `droppedAudio`.
struct SonioxSendBuffer: Sendable {
    struct Entry: Sendable, Equatable {
        let number: Int
        let message: WebSocketMessage
        /// For audio: the chunk and where it starts in the stream's audio.
        let audio: AudioChunk?
        let streamStart: Duration
    }

    private(set) var entries: [Entry] = []
    private(set) var lastNumber = 0
    /// Total audio sent on this stream: Soniox's clock for `start_ms`.
    private(set) var streamPosition: Duration = .zero
    private(set) var droppedAudio: Duration = .zero
    private var confirmedNumber = 0
    private var finalPosition: Duration = .zero

    mutating func appendAudio(_ chunk: AudioChunk) -> Entry {
        lastNumber += 1
        let entry = Entry(number: lastNumber, message: .binary(Self.pcm(chunk.samples)), audio: chunk, streamStart: streamPosition)
        streamPosition += chunk.duration
        entries.append(entry)
        trim()
        return entry
    }

    /// `finalize`, or the empty text frame that ends the stream. Pings are
    /// not numbered by Soniox and never go through here.
    mutating func appendControl(_ text: String) -> Entry {
        lastNumber += 1
        let entry = Entry(number: lastNumber, message: .text(text), audio: nil, streamStart: streamPosition)
        entries.append(entry)
        return entry
    }

    /// The server has every message up to `number`.
    mutating func confirm(upTo number: Int) {
        confirmedNumber = max(confirmedNumber, number)
        trim()
    }

    /// Soniox's `final_audio_proc_ms`: audio before it is final words now.
    mutating func markFinal(upTo position: Duration) {
        finalPosition = max(finalPosition, position)
        trim()
    }

    /// What to resend after `reconnected` reports `last_request`.
    func entries(after lastRequest: Int) -> [Entry] {
        entries.filter { $0.number > lastRequest }
    }

    /// Audio not yet turned into final words, cut at the exact sample, for
    /// a new stream when the old one cannot be continued.
    func unfinalizedAudio() -> [AudioChunk] {
        entries.compactMap { entry -> AudioChunk? in
            guard let chunk = entry.audio else { return nil }
            let end = entry.streamStart + chunk.duration
            guard end > finalPosition else { return nil }
            guard entry.streamStart < finalPosition else { return chunk }
            let skip = Int((finalPosition - entry.streamStart).milliseconds) * Budgets.audioSampleRate / 1_000
            let offset = Duration.microseconds(Int64(skip) * 1_000_000 / Int64(Budgets.audioSampleRate))
            return AudioChunk(channel: chunk.channel, samples: Array(chunk.samples.dropFirst(skip)), capturedAt: chunk.capturedAt + offset)
        }
    }

    private mutating func trim() {
        entries.removeAll { entry in
            guard entry.number <= confirmedNumber else { return false }
            guard let chunk = entry.audio else { return true }
            return entry.streamStart + chunk.duration <= finalPosition
        }
        var kept = entries.reduce(Duration.zero) { $0 + ($1.audio?.duration ?? .zero) }
        while kept > Budgets.sonioxResendBuffer, let index = entries.firstIndex(where: { $0.audio != nil }) {
            let duration = entries[index].audio?.duration ?? .zero
            entries.remove(at: index)
            kept -= duration
            droppedAudio += duration
        }
    }

    static func pcm(_ samples: [Int16]) -> Data {
        samples.map(\.littleEndian).withUnsafeBufferPointer { Data(buffer: $0) }
    }
}
