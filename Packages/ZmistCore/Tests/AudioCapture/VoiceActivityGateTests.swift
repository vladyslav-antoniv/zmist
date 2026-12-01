import Foundation
import Testing
@testable import ZmistCore

struct VoiceActivityGateTests {
    /// 20 ms of audio at 16 kHz.
    private let frame = 320

    private func silence(frames: Int) -> [Int16] { [Int16](repeating: 0, count: frame * frames) }

    /// A 440 Hz tone at about −12 dBFS: clearly voice for the gate.
    private func tone(frames: Int) -> [Int16] {
        (0..<(frame * frames)).map { index in
            Int16(8_000 * sin(2 * Double.pi * 440 * Double(index) / 16_000))
        }
    }

    private func feed(_ samples: [Int16], into gate: inout VoiceActivityGate, at start: Duration = .zero) -> [VoiceActivityGate.Output] {
        gate.process(AudioChunk(channel: .them, samples: samples, capturedAt: start))
    }

    private func sentSamples(_ outputs: [VoiceActivityGate.Output]) -> Int {
        outputs.reduce(0) { total, output in
            if case .audio(let chunk) = output { return total + chunk.samples.count }
            return total
        }
    }

    @Test func silenceSendsNothing() {
        var gate = VoiceActivityGate(channel: .them)
        #expect(feed(silence(frames: 500), into: &gate).isEmpty)
    }

    @Test func voiceIsSentWithThePreRollBeforeIt() {
        var gate = VoiceActivityGate(channel: .them)
        let outputs = feed(silence(frames: 50) + tone(frames: 10), into: &gate)
        let preRollFrames = Int(Budgets.gatePreRoll.milliseconds / 20)
        #expect(sentSamples(outputs) == frame * (preRollFrames + 10))
        guard case .audio(let first) = outputs.first else {
            Issue.record("expected audio first")
            return
        }
        #expect(first.capturedAt == .milliseconds((50 - preRollFrames) * 20))
    }

    @Test func aClickShorterThanTheMinimumVoiceIsDropped() {
        var gate = VoiceActivityGate(channel: .them)
        let outputs = feed(silence(frames: 20) + tone(frames: 1) + silence(frames: 50), into: &gate)
        #expect(outputs.isEmpty)
    }

    @Test func speechEndsOnceAfterTheHangoverAndTheHangoverIsSent() {
        var gate = VoiceActivityGate(channel: .me)
        let hangoverFrames = Int(Budgets.gateHangover.milliseconds / 20)
        let outputs = feed(tone(frames: 10) + silence(frames: 200), into: &gate)
        #expect(outputs.filter { $0 == .speechEnded }.count == 1)
        #expect(outputs.last == .speechEnded)
        #expect(sentSamples(outputs) == frame * (10 + hangoverFrames))
    }

    @Test func aShortPauseInsideSpeechDoesNotEndIt() {
        var gate = VoiceActivityGate(channel: .me)
        let hangoverFrames = Int(Budgets.gateHangover.milliseconds / 20)
        let outputs = feed(tone(frames: 10) + silence(frames: hangoverFrames - 1) + tone(frames: 10), into: &gate)
        #expect(!outputs.contains(.speechEnded))
    }

    @Test func framesSplitAcrossChunksAreJoined() {
        var gate = VoiceActivityGate(channel: .me)
        let samples = tone(frames: 10)
        var outputs = feed(Array(samples.prefix(1_000)), into: &gate)
        outputs += feed(Array(samples.dropFirst(1_000)), into: &gate, at: .microseconds(1_000 * 1_000_000 / 16_000))
        #expect(sentSamples(outputs) == frame * 10)
    }
}
