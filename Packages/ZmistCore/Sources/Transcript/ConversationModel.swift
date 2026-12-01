import Foundation
import Observation

/// Screen 6 «During a call»: the chat, the live lines, the problems.
@MainActor
@Observable
public final class ConversationModel {
    public let conversation: Conversation
    /// "Record only": no automatic paid requests, keys still answer.
    public let recordOnly: Bool
    public private(set) var messages: [StoredMessage] = []
    public private(set) var live: [Speaker: LiveUtterance] = [:]
    public private(set) var problems: [RecordingProblem] = []
    public private(set) var isRecording = false
    public private(set) var loadError: String?
    public var draft = ""
    /// Quick and detailed answers for this conversation.
    public var answers: AnswerCoordinator?

    private let store: any ConversationStore
    private var session: RecordingSession?
    private var listener: Task<Void, Never>?
    private var channels = 0

    public init(conversation: Conversation, store: any ConversationStore, recordOnly: Bool = false) {
        self.conversation = conversation
        self.store = store
        self.recordOnly = recordOnly
    }

    public func elapsed(at now: Date) -> Duration {
        let end = conversation.endedAt ?? (isRecording ? now : messages.last?.endedAt ?? conversation.startedAt)
        return .milliseconds(Int64(max(0, end.timeIntervalSince(conversation.startedAt)) * 1_000))
    }

    /// Transcription so far: Soniox bills every open stream for its whole
    /// duration. Answers join the meter in stage 3.
    public func transcriptionCost(at now: Date) -> Money {
        guard isRecording else { return .zero }
        return Pricing.transcriptionPrice(streamMilliseconds: elapsed(at: now).milliseconds) * Int64(channels)
    }

    /// Live lines in the order the chat shows them: the other side first.
    public var liveLines: [LiveUtterance] {
        [Speaker.them, .me].compactMap { live[$0] }
    }

    public func loadHistory() async {
        guard let id = conversation.id else { return }
        do {
            messages = try await store.messages(conversationId: id)
            loadError = nil
        } catch {
            loadError = String(describing: error)
        }
    }

    public func attach(_ session: RecordingSession, channels: Int) {
        self.session = session
        self.channels = channels
        isRecording = true
        listener = Task { [weak self] in
            for await update in session.updates {
                self?.apply(update)
            }
            self?.isRecording = false
        }
    }

    public func stopRecording() async {
        guard let session else { return }
        await session.stop()
        await listener?.value
        self.session = nil
        isRecording = false
        if let id = conversation.id {
            do {
                try await store.endConversation(id: id, at: Date())
            } catch {
                problems.append(.storage(String(describing: error)))
            }
        }
    }

    /// Enter (quick) or ⌘Enter (detailed) in the input field.
    public func askTyped(_ kind: AnswerKind) async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let answers, let id = conversation.id else { return }
        draft = ""
        let press = KeyPress(kind: kind, origin: .typed(text))
        messages.append(StoredMessage(conversationId: id, kind: .typedQuestion, text: text, startedAt: press.pressedAt, endedAt: press.pressedAt))
        await answers.handle(press)
    }

    /// The hotkeys: answer the other side's last utterance.
    public func askFromHotkey(_ kind: AnswerKind) async {
        await answers?.handle(KeyPress(kind: kind, origin: .hotkey))
    }

    /// Money spent in this conversation: everything logged, plus the
    /// transcription streams still open. Nil while the log is unread.
    public func totalCost(at now: Date) -> Money? {
        guard let logged = answers?.breakdown?.total else { return nil }
        return logged + transcriptionCost(at: now)
    }

    func report(_ problem: RecordingProblem) {
        if !problems.contains(problem) { problems.append(problem) }
    }

    func apply(_ update: RecordingUpdate) {
        switch update {
        case .live(let line, let channel):
            live[channel] = line
        case .stored(let message, let replacesLast):
            if replacesLast, let index = messages.lastIndex(where: { $0.kind == .utterance && $0.speaker == message.speaker }) {
                messages[index] = message
            } else {
                messages.append(message)
            }
        case .problem(let problem):
            if !problems.contains(problem) { problems.append(problem) }
        case .problemSolved(let problem):
            problems.removeAll { $0 == problem }
        }
    }
}
