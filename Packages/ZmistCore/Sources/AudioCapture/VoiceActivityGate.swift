import Foundation

/// Decides which audio is worth sending: voice, with a little before and
/// after it. Silence stays on the Mac (1.0 spec §2.3 «Soniox»).
///
/// ```
///  closed ──voice──▶ opening ──voice ≥ minimum──▶ open ──silence ≥ hangover──▶ closed
///    ▲                  │ silence (a click)          (emits .speechEnded)
///    └──────────────────┘
/// ```
public struct VoiceActivityGate: Sendable {
    public enum Output: Sendable, Equatable {
        case audio(AudioChunk)
        /// Voice stopped and the hangover passed: a good moment to finalize.
        case speechEnded
    }

    private struct Frame: Sendable {
        let samples: [Int16]
        let capturedAt: Duration
    }

    private enum State: Sendable {
        case closed
        case opening([Frame])
        case open(silentFrames: Int)
    }

    private let channel: Speaker
    private let frameSamples: Int
    private let minimumVoiceFrames: Int
    private let preRollFrames: Int
    private let hangoverFrames: Int
    private var state: State = .closed
    private var preRoll: [Frame] = []
    private var residual: [Int16] = []
    private var residualStart: Duration = .zero

    public init(channel: Speaker) {
        self.channel = channel
        let frame = Budgets.gateFrameDuration
        frameSamples = Int(Int64(Budgets.audioSampleRate) * frame.milliseconds / 1_000)
        minimumVoiceFrames = Int(Budgets.gateMinimumVoice.milliseconds / frame.milliseconds)
        preRollFrames = Int(Budgets.gatePreRoll.milliseconds / frame.milliseconds)
        hangoverFrames = Int(Budgets.gateHangover.milliseconds / frame.milliseconds)
    }

    /// Feeds captured audio; returns what to send, in order.
    public mutating func process(_ chunk: AudioChunk) -> [Output] {
        if residual.isEmpty { residualStart = chunk.capturedAt }
        residual.append(contentsOf: chunk.samples)
        var sent: [Frame] = []
        var outputs: [Output] = []
        while residual.count >= frameSamples {
            let frame = Frame(samples: Array(residual.prefix(frameSamples)), capturedAt: residualStart)
            residual.removeFirst(frameSamples)
            residualStart += Budgets.gateFrameDuration
            if step(frame, sending: &sent) {
                outputs.append(contentsOf: merged(sent))
                sent.removeAll()
                outputs.append(.speechEnded)
            }
        }
        outputs.append(contentsOf: merged(sent))
        return outputs
    }

    /// Advances the state by one frame. Returns true when speech just ended.
    private mutating func step(_ frame: Frame, sending sent: inout [Frame]) -> Bool {
        let voiced = Self.isVoiced(frame.samples)
        switch state {
        case .closed:
            if voiced {
                state = .opening([frame])
                if minimumVoiceFrames <= 1 { open(with: [frame], sending: &sent) }
            } else {
                remember(frame)
            }
        case .opening(var frames):
            frames.append(frame)
            if !voiced {
                frames.forEach { remember($0) }
                state = .closed
            } else if frames.count >= minimumVoiceFrames {
                open(with: frames, sending: &sent)
            } else {
                state = .opening(frames)
            }
        case .open(let silentFrames):
            sent.append(frame)
            let silence = voiced ? 0 : silentFrames + 1
            if silence >= hangoverFrames {
                state = .closed
                return true
            }
            state = .open(silentFrames: silence)
        }
        return false
    }

    private mutating func open(with frames: [Frame], sending sent: inout [Frame]) {
        sent.append(contentsOf: preRoll)
        sent.append(contentsOf: frames)
        preRoll.removeAll()
        state = .open(silentFrames: 0)
    }

    private mutating func remember(_ frame: Frame) {
        preRoll.append(frame)
        if preRoll.count > preRollFrames { preRoll.removeFirst(preRoll.count - preRollFrames) }
    }

    /// Consecutive frames become one chunk; a gap starts a new one.
    private func merged(_ frames: [Frame]) -> [Output] {
        var outputs: [Output] = []
        var samples: [Int16] = []
        var start: Duration?
        var expectedNext: Duration?
        for frame in frames {
            if let expected = expectedNext, frame.capturedAt != expected, let begin = start {
                outputs.append(.audio(AudioChunk(channel: channel, samples: samples, capturedAt: begin)))
                samples.removeAll()
                start = nil
            }
            if start == nil { start = frame.capturedAt }
            samples.append(contentsOf: frame.samples)
            expectedNext = frame.capturedAt + Budgets.gateFrameDuration
        }
        if let begin = start, !samples.isEmpty {
            outputs.append(.audio(AudioChunk(channel: channel, samples: samples, capturedAt: begin)))
        }
        return outputs
    }

    static func isVoiced(_ samples: [Int16]) -> Bool {
        guard !samples.isEmpty else { return false }
        let sumOfSquares = samples.reduce(0.0) { $0 + Double($1) * Double($1) }
        let rms = (sumOfSquares / Double(samples.count)).squareRoot()
        guard rms > 0 else { return false }
        let dbfs = 20 * log10(rms / Double(Int16.max))
        return dbfs > Budgets.gateVoiceThresholdDBFS
    }
}

extension Duration {
    /// Whole milliseconds, rounded down.
    public var milliseconds: Int64 {
        let (seconds, attoseconds) = components
        return seconds * 1_000 + attoseconds / 1_000_000_000_000_000
    }
}
