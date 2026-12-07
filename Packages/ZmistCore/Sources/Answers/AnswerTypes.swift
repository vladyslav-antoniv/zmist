import Foundation

public enum AnswerKind: String, Sendable, Codable {
    case quick, detailed
}

/// The user asked for an answer: a hotkey or Enter / ⌘Enter. Every answer
/// request is built from one; nothing generates without it
/// (CLAUDE.md «Core guardrails»).
public struct KeyPress: Sendable, Equatable {
    public enum Origin: Sendable, Equatable {
        case hotkey
        /// A typed question; its text is the question.
        case typed(String)
        /// «Try again» or «Answer with Sonnet» on a failed card: its question once more.
        case again(question: String, questionId: Int64?)
    }

    public let kind: AnswerKind
    public let origin: Origin
    public let pressedAt: Date
    /// «Answer with Sonnet»: a detailed answer on this model instead of the space's.
    public let detailedModel: DetailedModel?

    public init(kind: AnswerKind, origin: Origin, pressedAt: Date = Date(), detailedModel: DetailedModel? = nil) {
        self.kind = kind
        self.origin = origin
        self.pressedAt = pressedAt
        self.detailedModel = detailedModel
    }
}

/// An image waiting for the next answer (1.0 spec §4.7): the original for the
/// detailed model, a 1,280-pixel copy for the quick one.
public struct PendingImage: Sendable, Equatable {
    public let original: EncodedImage
    public let reduced: EncodedImage
    /// The `attachments` row, once saved.
    public var attachmentId: Int64?

    public init(original: EncodedImage, reduced: EncodedImage, attachmentId: Int64? = nil) {
        self.original = original
        self.reduced = reduced
        self.attachmentId = attachmentId
    }
}

public struct EncodedImage: Sendable, Equatable {
    public let jpeg: Data
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(jpeg: Data, pixelWidth: Int, pixelHeight: Int) {
        self.jpeg = jpeg
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// One answer card in the chat (screen 7).
public struct AnswerCard: Sendable, Equatable, Identifiable {
    public enum State: Sendable, Equatable {
        case streaming
        case finished
        case stopped
        case failed(AnswerFailure)
    }

    public let id: UUID
    public let createdAt: Date
    public let kind: AnswerKind
    public let model: ClaudeModel
    public let question: String
    public var text: String
    public var sources: [PageTag]
    public var citations: [Citation]
    public var state: State
    public var elapsed: Duration?
    public var cost: Money?
    /// The model hit `max_tokens`: the text is kept and saved, but it stops mid-way.
    public var isCutShort = false
    /// The stored answer row, once saved: "How the answer was built" reads it.
    public var messageId: Int64?
    /// The utterance or typed question it answers.
    public var questionId: Int64? = nil
    /// The image this answer was asked with; «Try again» sends it once more.
    public var screenshot: PendingImage? = nil

    /// «Try again», or «Answer with Sonnet» with `detailedModel`: a new key press for the same question.
    public func againPress(detailedModel: DetailedModel? = nil, at now: Date = Date()) -> KeyPress {
        KeyPress(kind: kind, origin: .again(question: question, questionId: questionId), pressedAt: now, detailedModel: detailedModel)
    }
}

/// What the card says about money (1.0 spec §7.3; unknown is not zero).
public enum AnswerPrice: Sendable, Equatable {
    /// Streaming, or nothing was sent.
    case none
    case known(Money)
    /// A request went out and no `usage` came back: Anthropic may bill it.
    case unknown
}

extension AnswerCard {
    public var price: AnswerPrice {
        if let cost { return .known(cost) }
        switch state {
        case .stopped, .failed(.claude): return .unknown
        case .streaming, .finished, .failed: return .none
        }
    }
}

/// Why an answer did not come. Recording goes on in every case.
public enum AnswerFailure: Sendable, Equatable {
    case noQuestion
    case dailyLimitReached
    case claude(ClaudeError)
    case refused(ClaudeRequestRefusal)
    case storage(String)
    /// The request ended without answer text: `pause_turn`, a tool asked for
    /// after the last tool round, or an empty reply.
    case noAnswer(stopReason: String)
}

/// How a streamed answer ended, read from the last `stop_reason` and its text.
enum AnswerEnding: Equatable {
    case complete
    case cutShort
    case failed(AnswerFailure)

    static func of(stopReason: String, text: String) -> AnswerEnding {
        if stopReason == "refusal" { return .failed(.refused(.declinedByClaude)) }
        guard !text.isEmpty else { return .failed(.noAnswer(stopReason: stopReason)) }
        switch stopReason {
        case "end_turn", "stop_sequence": return .complete
        case "max_tokens": return .cutShort
        default: return .failed(.noAnswer(stopReason: stopReason))
        }
    }
}
