import Foundation
import Testing
@testable import ZmistCore

struct SonioxSendBufferTests {
    /// `milliseconds` of audio whose samples count up from `first`.
    private func chunk(ms: Int, at capture: Int, first: Int16 = 0) -> AudioChunk {
        let count = ms * 16
        return AudioChunk(channel: .them, samples: (0..<count).map { first &+ Int16(truncatingIfNeeded: $0) }, capturedAt: .milliseconds(capture))
    }

    @Test func confirmedAndFinalAudioIsDropped() {
        var buffer = SonioxSendBuffer()
        _ = buffer.appendAudio(chunk(ms: 100, at: 0))
        _ = buffer.appendAudio(chunk(ms: 100, at: 100))
        buffer.confirm(upTo: 2)
        buffer.markFinal(upTo: .milliseconds(100))
        #expect(buffer.entries.map(\.number) == [2])
    }

    @Test func confirmedButUnfinishedAudioIsKeptForANewStream() {
        var buffer = SonioxSendBuffer()
        _ = buffer.appendAudio(chunk(ms: 100, at: 0))
        buffer.confirm(upTo: 1)
        #expect(buffer.entries.count == 1)
    }

    @Test func resendStartsRightAfterWhatTheServerReported() {
        var buffer = SonioxSendBuffer()
        for index in 0..<6 { _ = buffer.appendAudio(chunk(ms: 100, at: index * 100)) }
        #expect(buffer.entries(after: 4).map(\.number) == [5, 6])
        #expect(buffer.entries(after: 6).isEmpty)
    }

    @Test func numbersKeepGrowingAcrossControlMessages() {
        var buffer = SonioxSendBuffer()
        _ = buffer.appendAudio(chunk(ms: 100, at: 0))
        #expect(buffer.appendControl(#"{"type":"finalize"}"#).number == 2)
        #expect(buffer.appendAudio(chunk(ms: 100, at: 100)).number == 3)
    }

    @Test func neverMoreThanTheResendBufferOfAudio() {
        var buffer = SonioxSendBuffer()
        let seconds = Int(Budgets.sonioxResendBuffer.milliseconds / 1_000)
        for index in 0..<(seconds + 5) { _ = buffer.appendAudio(chunk(ms: 1_000, at: index * 1_000)) }
        let kept = buffer.entries.reduce(Duration.zero) { $0 + ($1.audio?.duration ?? .zero) }
        #expect(kept == Budgets.sonioxResendBuffer)
        #expect(buffer.droppedAudio == .seconds(5))
    }

    @Test func unfinalizedAudioIsCutAtTheExactSample() {
        var buffer = SonioxSendBuffer()
        _ = buffer.appendAudio(chunk(ms: 100, at: 5_000, first: 0))
        buffer.markFinal(upTo: .milliseconds(40))
        let left = buffer.unfinalizedAudio()
        #expect(left.count == 1)
        #expect(left[0].samples.first == 640)
        #expect(left[0].samples.count == 60 * 16)
        #expect(left[0].capturedAt == .milliseconds(5_040))
    }

    @Test func audioIsLittleEndianPCM() {
        let data = SonioxSendBuffer.pcm([1, -2])
        #expect(Array(data) == [0x01, 0x00, 0xFE, 0xFF])
    }
}

struct StreamTimelineTests {
    @Test func streamTimeMapsBackAcrossGateGaps() {
        var timeline = StreamTimeline()
        // 2 s of speech captured at 10 s, then 1 s captured at 30 s.
        timeline.record(streamStart: .zero, capturedAt: .seconds(10), length: .seconds(2))
        timeline.record(streamStart: .seconds(2), capturedAt: .seconds(30), length: .seconds(1))
        #expect(timeline.captureTime(at: .milliseconds(1_500)) == .milliseconds(11_500))
        #expect(timeline.captureTime(at: .milliseconds(2_500)) == .milliseconds(30_500))
    }

    @Test func contiguousPiecesBecomeOneSegment() {
        var timeline = StreamTimeline()
        timeline.record(streamStart: .zero, capturedAt: .seconds(10), length: .milliseconds(100))
        timeline.record(streamStart: .milliseconds(100), capturedAt: .milliseconds(10_100), length: .milliseconds(100))
        #expect(timeline.captureTime(at: .milliseconds(150)) == .milliseconds(10_150))
    }
}
