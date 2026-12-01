@preconcurrency import AVFoundation

/// The "me" channel: the microphone with voice processing on, so the other
/// side coming out of the speakers is suppressed (1.0 spec §2.1 «Capture»).
public final class MicrophoneSource: AudioSource, @unchecked Sendable {
    public let channel: Speaker = .me
    private let clock: RecordingClock
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var continuation: AsyncStream<AudioChunk>.Continuation?

    public init(clock: RecordingClock) {
        self.clock = clock
    }

    public func start() async throws -> AsyncStream<AudioChunk> {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw AudioCaptureError.permissionMissing(.microphone)
        }
        let input = engine.inputNode
        do {
            try input.setVoiceProcessingEnabled(true)
        } catch {
            throw AudioCaptureError.systemCallFailed(operation: "setVoiceProcessingEnabled", status: Int32((error as NSError).code))
        }
        let format = input.outputFormat(forBus: 0)
        let converter = try PCMConverter(from: format)
        let (stream, continuation) = AsyncStream<AudioChunk>.makeStream(bufferingPolicy: .bufferingNewest(500))
        lock.withLock { self.continuation = continuation }
        let clock = self.clock
        let bufferFrames = AVAudioFrameCount(format.sampleRate * Budgets.audioMessageDuration.seconds)
        input.installTap(onBus: 0, bufferSize: bufferFrames, format: format) { buffer, _ in
            let captured = clock.elapsed - .microseconds(Int64(Double(buffer.frameLength) / format.sampleRate * 1_000_000))
            let samples = converter.convert(buffer)
            guard !samples.isEmpty else { return }
            continuation.yield(AudioChunk(channel: .me, samples: samples, capturedAt: captured))
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw AudioCaptureError.systemCallFailed(operation: "AVAudioEngine.start", status: Int32((error as NSError).code))
        }
        return stream
    }

    public func stop() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        lock.withLock {
            continuation?.finish()
            continuation = nil
        }
    }
}
