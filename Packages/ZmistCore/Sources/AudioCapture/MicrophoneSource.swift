@preconcurrency import AVFoundation

/// The "me" channel: the microphone that is the Mac's input, followed when
/// the user plugs another one in (1.0 spec §2.1 «Capture»).
public final class MicrophoneSource: AudioSource, @unchecked Sendable {
    public let channel: Speaker = .me
    private let clock: RecordingClock
    private let lock = NSLock()
    /// Replaced on every restart: an engine whose device went away can keep
    /// reporting the old format.
    private var engine = AVAudioEngine()
    private var continuation: AsyncStream<AudioChunk>.Continuation?
    private var observer: NSObjectProtocol?
    private var retryPending = false
    private let restartQueue = DispatchQueue(label: "zmist.microphone-restart")

    public init(clock: RecordingClock) {
        self.clock = clock
    }

    public func start() async throws -> AsyncStream<AudioChunk> {
        // Onboarding asks once, but a rebuilt or re-signed app is a new app to
        // macOS: ask here too instead of failing without a prompt.
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw AudioCaptureError.permissionMissing(.microphone)
        }
        let (stream, continuation) = AsyncStream<AudioChunk>.makeStream(bufferingPolicy: .bufferingNewest(500))
        try lock.withLock {
            self.continuation = continuation
            try run(engine, continuation)
            observe(engine)
        }
        return stream
    }

    /// A microphone plugged in or pulled out stops the engine for good:
    /// without this the user's side goes silent until the next recording.
    /// Called under the lock.
    private func observe(_ engine: AVAudioEngine) {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        let restartQueue = self.restartQueue
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            restartQueue.async { [weak self] in self?.restartAfterDeviceChange(isRetry: false) }
        }
    }

    /// Taps the microphone that is the input now, in its own format, and
    /// starts the engine.
    private func run(_ engine: AVAudioEngine, _ continuation: AsyncStream<AudioChunk>.Continuation) throws {
        let input = engine.inputNode
        if Budgets.microphoneVoiceProcessing {
            do {
                try input.setVoiceProcessingEnabled(true)
            } catch {
                throw AudioCaptureError.systemCallFailed(operation: "setVoiceProcessingEnabled", status: Int32((error as NSError).code))
            }
            // Voice processing turns the sound of other apps down by default;
            // the call must stay as loud as it was.
            var ducking = AVAudioVoiceProcessingOtherAudioDuckingConfiguration()
            ducking.enableAdvancedDucking = false
            ducking.duckingLevel = .min
            input.voiceProcessingOtherAudioDuckingConfiguration = ducking
        }
        let format = input.outputFormat(forBus: 0)
        DebugLog.write("microphone: format \(format)")
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioCaptureError.formatNotSupported }
        let converter = try PCMConverter(from: format)
        let clock = self.clock
        let bufferFrames = AVAudioFrameCount(format.sampleRate * Budgets.audioMessageDuration.seconds)
        // A format the device no longer has makes `installTap` raise, not throw.
        try ObjCExceptions.catching("AVAudioInputNode.installTap") {
            input.installTap(onBus: 0, bufferSize: bufferFrames, format: format) { buffer, _ in
                let captured = clock.elapsed - .microseconds(Int64(Double(buffer.frameLength) / format.sampleRate * 1_000_000))
                let samples = converter.convert(buffer)
                guard !samples.isEmpty else { return }
                continuation.yield(AudioChunk(channel: .me, samples: samples, capturedAt: captured))
            }
            engine.prepare()
        }
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw AudioCaptureError.systemCallFailed(operation: "AVAudioEngine.start", status: Int32((error as NSError).code))
        }
        DebugLog.write("microphone: engine started")
    }

    /// On a new engine; if the device is not ready, once more a second later,
    /// then the stream ends and the recording shows the microphone stopped.
    private func restartAfterDeviceChange(isRetry: Bool) {
        // Under the lock, so a stop cannot run in the middle of a restart.
        lock.withLock {
            guard let continuation else { return }
            // A device change while a retry waited has restarted already.
            if isRetry, !retryPending { return }
            retryPending = false
            DebugLog.write(isRetry ? "microphone: trying again" : "microphone: the device changed, starting again")
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            let fresh = AVAudioEngine()
            engine = fresh
            observe(fresh)
            do {
                try run(fresh, continuation)
            } catch {
                DebugLog.write("microphone: could not start again: \(error)")
                if isRetry {
                    continuation.finish()
                    self.continuation = nil
                } else {
                    retryPending = true
                    restartQueue.asyncAfter(deadline: .now() + Budgets.microphoneRestartRetryDelay.seconds) { [weak self] in
                        self?.restartAfterDeviceChange(isRetry: true)
                    }
                }
            }
        }
    }

    public func stop() async {
        let token = lock.withLock {
            defer { observer = nil }
            return observer
        }
        if let token { NotificationCenter.default.removeObserver(token) }
        lock.withLock {
            continuation?.finish()
            continuation = nil
            retryPending = false
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }
}
