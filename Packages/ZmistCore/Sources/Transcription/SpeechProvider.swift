import Foundation

/// One recognized word or sub-word.
public struct SpeechToken: Sendable, Equatable {
    public let text: String
    /// Position in the channel's audio as captured (gate gaps removed).
    public let start: Duration
    public let end: Duration
    public let isFinal: Bool

    public init(text: String, start: Duration, end: Duration, isFinal: Bool) {
        self.text = text
        self.start = start
        self.end = end
        self.isFinal = isFinal
    }
}

/// Names and terms that help the recognizer spell rare words (1.0 spec §2.3).
public struct SpeechContext: Sendable, Equatable {
    public var terms: [String]
    public var topic: String
    public var description: String

    public init(terms: [String] = [], topic: String = "", description: String = "") {
        self.terms = terms
        self.topic = topic
        self.description = description
    }
}

public enum SpeechError: Error, Equatable, Sendable {
    case missingKey
    case invalidKey
    case balanceEmpty
    /// The service refused the request as malformed — a bug on our side.
    case rejected(String)
    /// The connection is gone and could not be restored.
    case connectionLost
    case serviceUnavailable(String)
}

public enum SpeechEvent: Sendable, Equatable {
    /// Words that will not change, then the current guess for what follows.
    case tokens(final: [SpeechToken], provisional: [SpeechToken])
    /// The speaker finished a thought: everything final so far is one utterance.
    case utteranceEnded
    /// The connection dropped; audio is kept and will be resent.
    case reconnecting
    case reconnected
    case failed(SpeechError)
    /// Audio older than the resend buffer was dropped during a long outage.
    case audioLost(Duration)
    /// One service stream closed. Soniox bills the whole time a stream is
    /// open, not only the audio sent.
    case streamClosed(billedDuration: Duration)
}

/// Turns one channel of audio into text. Soniox today; replaceable.
public protocol SpeechProvider: Sendable {
    func openStream(channel: Speaker, context: SpeechContext) async throws -> any SpeechStream
}

public protocol SpeechStream: Sendable {
    var events: AsyncStream<SpeechEvent> { get }
    func send(_ chunk: AudioChunk) async
    /// Asks the service to finalize what it heard so far (the gate closed).
    func finalizePending() async
    /// Ends the stream and waits for the last words.
    func finish() async
}
