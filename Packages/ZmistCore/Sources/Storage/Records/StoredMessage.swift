import Foundation
import GRDB

public enum Speaker: String, Codable, Sendable {
    /// The microphone channel.
    case me
    /// The call-audio channel.
    case them
}

public enum MessageKind: String, Codable, Sendable {
    case utterance
    case typedQuestion = "typed_question"
    case quickAnswer = "quick_answer"
    case detailedAnswer = "detailed_answer"
}

/// A row of the chat: an utterance, a typed question or an answer.
public struct StoredMessage: Sendable, Hashable, Identifiable, TableRecord, SnakeCaseRecord {
    public static let databaseTableName = "messages"

    public var id: Int64?
    public var conversationId: Int64
    public var kind: MessageKind
    /// Set for utterances only.
    public var speaker: Speaker?
    public var text: String
    public var startedAt: Date
    public var endedAt: Date
    public var model: ClaudeModel?
    public var sources: [PageTag]?
    public var questionMessageId: Int64?

    public init(
        id: Int64? = nil,
        conversationId: Int64,
        kind: MessageKind,
        speaker: Speaker? = nil,
        text: String,
        startedAt: Date,
        endedAt: Date,
        model: ClaudeModel? = nil,
        sources: [PageTag]? = nil,
        questionMessageId: Int64? = nil
    ) {
        self.id = id
        self.conversationId = conversationId
        self.kind = kind
        self.speaker = speaker
        self.text = text
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.model = model
        self.sources = sources
        self.questionMessageId = questionMessageId
    }
}
