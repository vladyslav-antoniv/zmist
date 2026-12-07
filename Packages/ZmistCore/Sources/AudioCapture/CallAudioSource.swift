@preconcurrency import AVFoundation
import CoreAudio

/// The "them" channel: one Core Audio tap on the call apps, mixed to one
/// stream (1.0 spec §2.1 «Capture»). Needs macOS 14.4 and the
/// "Screen & System Audio Recording" permission; a denied tap delivers
/// silence, not an error.
public final class CallAudioSource: AudioSource, @unchecked Sendable {
    public let channel: Speaker = .them
    private let clock: RecordingClock
    private let queue = DispatchQueue(label: "zmist.call-audio")
    private let lock = NSLock()
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var continuation: AsyncStream<AudioChunk>.Continuation?

    public init(clock: RecordingClock) {
        self.clock = clock
    }

    public func start() async throws -> AsyncStream<AudioChunk> {
        // A tap on the call apps running now misses a call that opens after
        // «Start»: a browser's audio process appears with its first sound. So
        // the tap takes all system audio except what runs now and is not a
        // call app; a process that starts later is heard.
        // Without the system-audio permission a tap delivers silence and no
        // error. A rebuilt app loses it without a word, so ask and check
        // before building the tap.
        let probe = TCCSystemAudioProbe()
        var permission = await probe.currentState()
        if permission == .notAsked { permission = await probe.requestAccess() }
        DebugLog.write("call audio: system audio permission \(permission)")
        guard permission != .denied else { throw AudioCaptureError.permissionMissing(.systemAudio) }

        let others = try CoreAudioProcesses.otherProcessObjectIDs()
        let known = CoreAudioProcesses.knownBundleIDs()
        DebugLog.write("call audio: heard now: \(known.filter { CallApps.isCallApp(bundleID: $0) }.joined(separator: ", "))")
        DebugLog.write("call audio: left out: \(known.filter { !CallApps.isCallApp(bundleID: $0) }.joined(separator: ", "))")
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: others)
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        description.isPrivate = true

        var tap = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(description, &tap), "AudioHardwareCreateProcessTap")
        lock.withLock { tapID = tap }

        let outputUID = try CoreAudioProcesses.defaultOutputDeviceUID()
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Zmist call audio",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregate), "AudioHardwareCreateAggregateDevice")
        lock.withLock { aggregateID = aggregate }

        var streamDescription = try CoreAudioProcesses.tapFormat(tap)
        guard let format = AVAudioFormat(streamDescription: &streamDescription) else { throw AudioCaptureError.formatNotSupported }
        DebugLog.write("call audio: tap format \(format), \(others.count) processes excluded")
        let converter = try PCMConverter(from: format)
        let (stream, continuation) = AsyncStream<AudioChunk>.makeStream(bufferingPolicy: .bufferingNewest(500))
        lock.withLock { self.continuation = continuation }

        let clock = self.clock
        var proc: AudioDeviceIOProcID?
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, queue) { _, inputData, _, _, _ in
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: inputData, deallocator: nil) else { return }
            let captured = clock.elapsed - .microseconds(Int64(Double(buffer.frameLength) / format.sampleRate * 1_000_000))
            let samples = converter.convert(buffer)
            guard !samples.isEmpty else { return }
            continuation.yield(AudioChunk(channel: .them, samples: samples, capturedAt: captured))
        }, "AudioDeviceCreateIOProcIDWithBlock")
        lock.withLock { procID = proc }
        try check(AudioDeviceStart(aggregate, proc), "AudioDeviceStart")
        DebugLog.write("call audio: started")
        return stream
    }

    public func stop() async {
        let (aggregate, proc, tap, continuation) = lock.withLock { (aggregateID, procID, tapID, self.continuation) }
        if let proc {
            AudioDeviceStop(aggregate, proc)
            AudioDeviceDestroyIOProcID(aggregate, proc)
        }
        if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        continuation?.finish()
        lock.withLock {
            aggregateID = AudioObjectID(kAudioObjectUnknown)
            tapID = AudioObjectID(kAudioObjectUnknown)
            procID = nil
            self.continuation = nil
        }
    }

    private func check(_ status: OSStatus, _ operation: String) throws {
        guard status == noErr else { throw AudioCaptureError.systemCallFailed(operation: operation, status: status) }
    }
}

/// Reads Core Audio's process list and device properties.
enum CoreAudioProcesses {
    static func callAppObjectIDs() throws -> [AudioObjectID] {
        let all: [AudioObjectID] = try readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
        return all.filter { process in
            guard let bundleID = try? readString(process, kAudioProcessPropertyBundleID) else { return false }
            return CallApps.isCallApp(bundleID: bundleID)
        }
    }

    /// Every process Core Audio knows now that is not a call app.
    static func otherProcessObjectIDs() throws -> [AudioObjectID] {
        let all: [AudioObjectID] = try readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
        return all.filter { process in
            guard let bundleID = try? readString(process, kAudioProcessPropertyBundleID) else { return true }
            return !CallApps.isCallApp(bundleID: bundleID)
        }
    }

    /// Bundle ids of every process Core Audio knows now, for the debug log.
    static func knownBundleIDs() -> [String] {
        guard let all: [AudioObjectID] = try? readArray(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) else {
            return []
        }
        return all.compactMap { try? readString($0, kAudioProcessPropertyBundleID) }
    }

    /// The Mac's own speakers or a display's: the microphone hears them.
    /// Anything else (wired or Bluetooth headphones, a USB headset) is taken
    /// for headphones.
    static func outputIsLoudspeaker() -> Bool {
        // `try?` on the generic `readValue` lets the compiler read the value as
        // an optional of the wrong size; a typed `let` and `try` do not.
        let device: AudioObjectID
        do {
            device = try readValue(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
        } catch {
            DebugLog.write("audio output: the default device cannot be read: \(error)")
            return false
        }
        let uid = (try? readString(device, kAudioDevicePropertyDeviceUID)) ?? ""
        var transport: UInt32 = 0
        do {
            transport = try readValue(device, kAudioDevicePropertyTransportType)
        } catch {
            DebugLog.write("audio output: the transport of \(uid) cannot be read: \(error)")
        }
        let loud = uid == "BuiltInSpeakerDevice" || transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort
        DebugLog.write("audio output: \(uid), loudspeaker \(loud)")
        return loud
    }

    static func defaultOutputDeviceUID() throws -> String {
        let device: AudioObjectID = try readValue(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultSystemOutputDevice)
        return try readString(device, kAudioDevicePropertyDeviceUID)
    }

    static func tapFormat(_ tap: AudioObjectID) throws -> AudioStreamBasicDescription {
        try readValue(tap, kAudioTapPropertyFormat)
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func readValue<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> T {
        var address = address(selector)
        var size = UInt32(MemoryLayout<T>.size)
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { pointer.deallocate() }
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        guard status == noErr else { throw AudioCaptureError.systemCallFailed(operation: "read \(selector)", status: status) }
        return pointer.pointee
    }

    private static func readArray<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> [T] {
        var address = address(selector)
        var size: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size)
        guard status == noErr else { throw AudioCaptureError.systemCallFailed(operation: "size \(selector)", status: status) }
        let count = Int(size) / MemoryLayout<T>.stride
        guard count > 0 else { return [] }
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: count)
        defer { pointer.deallocate() }
        status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, pointer)
        guard status == noErr else { throw AudioCaptureError.systemCallFailed(operation: "read \(selector)", status: status) }
        return Array(UnsafeBufferPointer(start: pointer, count: Int(size) / MemoryLayout<T>.stride))
    }

    private static func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) throws -> String {
        var address = address(selector)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var value: Unmanaged<CFString>?
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        guard status == noErr, let string = value?.takeRetainedValue() else {
            throw AudioCaptureError.systemCallFailed(operation: "read \(selector)", status: status)
        }
        return string as String
    }
}

/// Where the Mac plays sound. Loudspeakers send the other side's voice back
/// into the microphone; headphones do not.
public enum AudioOutput {
    public static var isLoudspeaker: Bool { CoreAudioProcesses.outputIsLoudspeaker() }
}
