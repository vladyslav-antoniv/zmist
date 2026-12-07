@preconcurrency import AVFoundation

/// Converts whatever a device delivers to 16 kHz mono `Int16`.
final class PCMConverter: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let output: AVAudioFormat
    /// Empty outputs in a row. A resampler may hold its first frames back,
    /// so one empty output is not yet a fault.
    private var emptyOutputs = 0

    init(from input: AVAudioFormat) throws {
        guard let output = AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: Double(Budgets.audioSampleRate), channels: 1, interleaved: true
        ), let converter = AVAudioConverter(from: input, to: output) else {
            throw AudioCaptureError.formatNotSupported
        }
        // Voice processing can report several input channels; the converter
        // cannot mix more than two down to one. The voice is in the first.
        if input.channelCount > 2 { converter.channelMap = [0] }
        self.output = output
        self.converter = converter
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Int16] {
        let ratio = output.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return [] }
        let input = SingleInput(buffer)
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            guard let next = input.take() else {
                status.pointee = .noDataNow
                return nil
            }
            status.pointee = .haveData
            return next
        }
        guard error == nil, converted.frameLength > 0, let channel = converted.int16ChannelData?[0] else {
            emptyOutputs += 1
            if emptyOutputs == Budgets.converterEmptyOutputsReported {
                DebugLog.write("audio: conversion gave nothing \(emptyOutputs) times in a row (\(error?.localizedDescription ?? "no error")) from \(buffer.format), \(buffer.frameLength) frames")
            }
            return []
        }
        emptyOutputs = 0
        return Array(UnsafeBufferPointer(start: channel, count: Int(converted.frameLength)))
    }
}

/// Hands the converter one buffer, once. The converter calls its input block
/// synchronously, inside `convert`.
private final class SingleInput: @unchecked Sendable {
    private var buffer: AVAudioPCMBuffer?

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func take() -> AVAudioPCMBuffer? {
        defer { buffer = nil }
        return buffer
    }
}

/// The recording's clock: chunks from both channels share one zero.
public struct RecordingClock: Sendable {
    private let start = ContinuousClock.now

    public init() {}

    public var elapsed: Duration { ContinuousClock.now - start }
}
