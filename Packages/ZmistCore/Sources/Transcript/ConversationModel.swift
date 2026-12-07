import Foundation
import Observation

/// Screen 6 «During a call»: the chat, the live lines, the problems.
@MainActor
@Observable
public final class ConversationModel {
    public let conversation: Conversation
    /// "Record only": no automatic paid requests, keys still answer.
    public let recordOnly: Bool
    /// The space's name for the other side, shown above their lines.
    public let otherSideLabel: String
    public private(set) var messages: [StoredMessage] = []
    public private(set) var live: [Speaker: LiveUtterance] = [:]
    public private(set) var problems: [RecordingProblem] = []
    public private(set) var isRecording = false
    public private(set) var loadError: String?
    public var draft = ""
    /// Quick and detailed answers for this conversation.
    public var answers: AnswerCoordinator?
    /// Screen 13, once the conversation has ended.
    public var afterCall: AfterCallModel?
    /// A screenshot or pasted image waiting for the next answer (screen 8).
    public private(set) var pendingImage: PendingImage?

    private let store: any ConversationStore
    private var session: RecordingSession?
    private var listener: Task<Void, Never>?
    private var channels = 0

    public init(conversation: Conversation, store: any ConversationStore, recordOnly: Bool = false, otherSideLabel: String) {
        self.conversation = conversation
        self.store = store
        self.recordOnly = recordOnly
        self.otherSideLabel = otherSideLabel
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
        await answers.handle(press, takeScreenshot: takePendingImage)
    }

    /// The hotkeys: answer the other side's last utterance.
    public func askFromHotkey(_ kind: AnswerKind) async {
        await answers?.handle(KeyPress(kind: kind, origin: .hotkey), takeScreenshot: takePendingImage, live: liveLines)
    }

    /// A screenshot only attaches itself; the answer is a separate key (§1.1).
    /// The image is saved under `shots/` and recorded as an attachment.
    public func attachImage(_ image: PendingImage, kind: AttachmentKind, saveTo folders: MaterialFolders) async {
        guard let id = conversation.id else { return }
        let path = "shots/\(id)-\(UUID().uuidString).jpg"
        do {
            try folders.write(image.original.jpeg, to: path)
            let attachmentId = try await store.insertAttachment(Attachment(
                conversationId: id, kind: kind, path: path, pixelWidth: image.original.pixelWidth, pixelHeight: image.original.pixelHeight
            ))
            var saved = image
            saved.attachmentId = attachmentId
            pendingImage = saved
        } catch {
            report(.storage(String(describing: error)))
        }
    }

    public func discardPendingImage() {
        pendingImage = nil
    }

    private func takePendingImage() -> PendingImage? {
        defer { pendingImage = nil }
        return pendingImage
    }

    /// The floating panel's three lines (screen 10): the question, the
    /// latest answer, and what Zmist is doing.
    /// The question is the one the latest answer was given to; before any
    /// answer, the line a hotkey would answer now.
    public var floatingLines: (question: String?, answer: String?) {
        let card = answers?.cards.last
        let asked = card.flatMap { $0.question.isEmpty ? nil : $0.question }
        let question = asked ?? ConversationWindow.lastQuestion(in: messages)?.text
        // Over a presentation there is room for one thing: the words to say.
        let answer = card.flatMap { card -> String? in
            let parts = SpokenPart.split(PageTagParser.visibleText(card.text))
            let shown = parts.spoken ?? parts.main
            return shown.isEmpty ? nil : shown
        }
        return (question, answer)
    }

    /// Money spent in this conversation: everything logged, plus the
    /// transcription streams still open. Nil while the log is unread.
    public func totalCost(at now: Date) -> Money? {
        guard let logged = answers?.breakdown?.total else { return nil }
        return logged + transcriptionCost(at: now)
    }

    public func report(_ problem: RecordingProblem) {
        if !problems.contains(problem) { problems.append(problem) }
    }

    /// The "check the sound" hint after 30 s with not one word from the
    /// other side; it goes away when they speak.
    public func checkOtherSide(now: Date) {
        guard isRecording, !heardOtherSide,
              now.timeIntervalSince(conversation.startedAt) >= Budgets.otherSideSilenceHint.seconds else { return }
        report(.otherSideSilent)
    }

    private var heardOtherSide = false

    private func otherSideSpoke() {
        heardOtherSide = true
        problems.removeAll { $0 == .otherSideSilent }
    }

    func apply(_ update: RecordingUpdate) {
        switch update {
        case .live(let line, let channel):
            live[channel] = line
            if channel == .them, let line, !line.text.isEmpty { otherSideSpoke() }
        case .stored(let message, let replacesLast):
            if message.speaker == .them { otherSideSpoke() }
            if message.speaker == .me, EchoDetector.isEcho(message, among: messages) { report(.echo) }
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
