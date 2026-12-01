import Foundation
import Observation

/// The one recording the app may have at a time, shared by the window and
/// the menu bar (screens 6 and 16).
@MainActor
@Observable
public final class RecordingController {
    public private(set) var active: ConversationModel?
    public private(set) var startError: String?

    private let conversations: any ConversationStore
    private let makeDependencies: @MainActor () -> RecordingSession.Dependencies

    public init(conversations: any ConversationStore, makeDependencies: @escaping @MainActor () -> RecordingSession.Dependencies) {
        self.conversations = conversations
        self.makeDependencies = makeDependencies
    }

    public var isRecording: Bool { active?.isRecording == true }

    /// Creates the conversation and starts both channels. A second call while
    /// starting or recording does nothing.
    @discardableResult
    public func startRecording(space: Space, topic: String, recordOnly: Bool, terms: [String] = []) async -> ConversationModel? {
        guard active == nil, let spaceId = space.id else { return active }
        let start = Date()
        do {
            let conversation = try await conversations.startConversation(spaceId: spaceId, topic: topic, at: start)
            guard let conversationId = conversation.id else { return nil }
            let model = ConversationModel(conversation: conversation, store: conversations, recordOnly: recordOnly)
            active = model
            let dependencies = makeDependencies()
            let session = RecordingSession(
                dependencies: dependencies, conversationId: conversationId, recordingStart: start,
                context: SpeechContext(terms: terms, topic: topic, description: space.description)
            )
            model.attach(session, channels: dependencies.sources.count)
            try await session.start()
            startError = nil
            return model
        } catch {
            startError = String(describing: error)
            await active?.stopRecording()
            active = nil
            return nil
        }
    }

    public func stopRecording() async {
        guard let model = active else { return }
        await model.stopRecording()
    }

    /// Leaves the finished conversation's screen.
    public func closeConversation() {
        guard active?.isRecording != true else { return }
        active = nil
    }
}
