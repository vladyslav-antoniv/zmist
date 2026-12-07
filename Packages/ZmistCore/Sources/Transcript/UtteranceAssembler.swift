import Foundation

/// A finished utterance, ready to store.
public struct FinalUtterance: Sendable, Equatable {
    public let speaker: Speaker
    public let text: String
    /// On the recording's clock.
    public let start: Duration
    public let end: Duration
}

/// Turns both channels' speech events into chat rows (1.0 spec §2.4).
///
/// Final words collect into the open utterance of their channel; an
/// endpoint closes it. A closed utterance that follows the previous one of
/// the same channel within `utteranceMergeGap`, with nobody else in
/// between, is merged into it instead of starting a new bubble.
/// Provisional words are shown live and never stored.
public struct UtteranceAssembler: Sendable {
    public enum Output: Sendable, Equatable {
        case live(LiveUtterance?, channel: Speaker)
        case insert(FinalUtterance)
        /// Replace the last stored utterance with this longer one.
        case extendLast(FinalUtterance)
    }

    private struct OpenUtterance: Sendable {
        var finals: [SpeechToken] = []
        var provisional: [SpeechToken] = []
    }

    private let recordingStart: Date
    private var open: [Speaker: OpenUtterance] = [:]
    private var lastStored: FinalUtterance?

    public init(recordingStart: Date) {
        self.recordingStart = recordingStart
    }

    public mutating func handle(_ event: SpeechEvent, from channel: Speaker) -> [Output] {
        switch event {
        case .tokens(let finals, let provisional):
            var utterance = open[channel] ?? OpenUtterance()
            utterance.finals += finals
            utterance.provisional = provisional
            open[channel] = utterance
            return [.live(liveLine(channel), channel: channel)]
        case .utteranceEnded:
            return close(channel)
        case .reconnecting, .reconnected, .failed, .audioLost, .streamClosed:
            return []
        }
    }

    /// The stream ended: what is final is stored, guesses are dropped.
    public mutating func closeAll() -> [Output] {
        [Speaker.them, .me].flatMap { close($0) }
    }

    private mutating func close(_ channel: Speaker) -> [Output] {
        let utterance = open.removeValue(forKey: channel) ?? OpenUtterance()
        let text = Self.joined(utterance.finals)
        guard !text.isEmpty, let first = utterance.finals.first, let last = utterance.finals.last else {
            return [.live(nil, channel: channel)]
        }
        let finished = FinalUtterance(speaker: channel, text: text, start: first.start, end: last.end)
        if let previous = lastStored, previous.speaker == channel, finished.start - previous.end <= Budgets.utteranceMergeGap {
            let merged = FinalUtterance(speaker: channel, text: previous.text + " " + text, start: previous.start, end: finished.end)
            lastStored = merged
            return [.extendLast(merged), .live(nil, channel: channel)]
        }
        lastStored = finished
        return [.insert(finished), .live(nil, channel: channel)]
    }

    private func liveLine(_ channel: Speaker) -> LiveUtterance? {
        guard let utterance = open[channel] else { return nil }
        let text = Self.joined(utterance.finals + utterance.provisional)
        guard !text.isEmpty, let first = (utterance.finals + utterance.provisional).first else { return nil }
        return LiveUtterance(speaker: channel, text: text, startedAt: recordingStart.addingTimeInterval(first.start.seconds))
    }

    static func joined(_ tokens: [SpeechToken]) -> String {
        tokens.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension Duration {
    public var seconds: TimeInterval {
        let (whole, attoseconds) = components
        return TimeInterval(whole) + TimeInterval(attoseconds) / 1e18
    }
}
