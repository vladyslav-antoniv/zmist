import Foundation

/// A piece of one channel's audio: 16 kHz, mono, signed 16-bit PCM.
public struct AudioChunk: Sendable, Equatable {
    public let channel: Speaker
    public let samples: [Int16]
    /// When the first sample was captured, on the recording's clock.
    public let capturedAt: Duration

    public init(channel: Speaker, samples: [Int16], capturedAt: Duration) {
        self.channel = channel
        self.samples = samples
        self.capturedAt = capturedAt
    }

    public var duration: Duration {
        .microseconds(Int64(samples.count) * 1_000_000 / Int64(Budgets.audioSampleRate))
    }
}

public enum AudioCaptureError: Error, Equatable, Sendable {
    case permissionMissing(PermissionKind)
    /// A Core Audio or AVAudioEngine call failed; `status` is its `OSStatus`.
    case systemCallFailed(operation: String, status: Int32)
    case formatNotSupported
    /// An AVFoundation call raised an Objective-C exception instead of failing.
    case raised(operation: String, reason: String)
}

/// One channel of sound: the microphone ("me") or the call apps ("them").
/// Implementations deliver `AudioChunk`s already converted to 16 kHz mono.
public protocol AudioSource: Sendable {
    var channel: Speaker { get }
    /// Starts capture. The stream ends when `stop()` is called.
    func start() async throws -> AsyncStream<AudioChunk>
    func stop() async
}
