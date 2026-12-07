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
    private let answers: AnswerEnvironment?
    private let materials: (any MaterialAdding)?
    private var background: [Task<Void, Never>] = []
    private var isStarting = false
    /// «Stop» pressed while starting: it waits for the start, then stops.
    private var stopWaiters: [CheckedContinuation<Void, Never>] = []

    public init(
        conversations: any ConversationStore, answers: AnswerEnvironment? = nil, materials: (any MaterialAdding)? = nil,
        makeDependencies: @escaping @MainActor () -> RecordingSession.Dependencies
    ) {
        self.conversations = conversations
        self.answers = answers
        self.materials = materials
        self.makeDependencies = makeDependencies
    }

    /// Answers for any conversation, recording or not: typed questions work
    /// without a call (1.0 spec §1.1).
    public func makeAnswerCoordinator(for conversation: Conversation, space: Space) -> AnswerCoordinator? {
        guard let answers, let conversationId = conversation.id else { return nil }
        return AnswerCoordinator(conversation: conversation, dependencies: answers.dependencies(space: space, conversationId: conversationId))
    }

    public func makeAfterCallModel(for conversation: Conversation, otherSideLabel: String) -> AfterCallModel? {
        guard let answers else { return nil }
        return AfterCallModel(conversation: conversation, otherSideLabel: otherSideLabel, environment: answers)
    }

    public var isRecording: Bool { active?.isRecording == true }

    /// Creates the conversation and starts both channels, then attaches the
    /// materials picked before the call. A second call while starting or
    /// recording does nothing.
    @discardableResult
    public func startRecording(
        space: Space, topic: String, recordOnly: Bool, terms: [String] = [], materials picked: [MaterialSource] = []
    ) async -> ConversationModel? {
        // A conversation that has ended stays on screen until the next one
        // starts; it must not block that start.
        if let current = active {
            guard !current.isRecording else { return current }
            active = nil
        }
        guard !isStarting, let spaceId = space.id else { return nil }
        isStarting = true
        defer {
            isStarting = false
            let waiters = stopWaiters
            stopWaiters.removeAll()
            waiters.forEach { $0.resume() }
        }
        let start = Date()
        do {
            let conversation = try await conversations.startConversation(spaceId: spaceId, topic: topic, at: start, recordOnly: recordOnly)
            guard let conversationId = conversation.id else { return nil }
            let model = ConversationModel(conversation: conversation, store: conversations, recordOnly: recordOnly, otherSideLabel: space.otherSideLabel)
            active = model
            let dependencies = makeDependencies()
            let session = RecordingSession(
                dependencies: dependencies, conversationId: conversationId, recordingStart: start,
                context: SpeechContext(terms: terms, topic: topic, description: space.description)
            )
            model.attach(session, channels: dependencies.sources.count)
            model.answers = makeAnswerCoordinator(for: conversation, space: space)
            try await session.start()
            startError = nil
            attach(picked, to: conversationId, model: model)
            // A «Stop» is waiting: nothing to start only to cancel at once.
            guard stopWaiters.isEmpty else { return model }
            remindToShareAWindow(model)
            watchTheOtherSide(model)
            if !recordOnly { startBackgroundWork(model: model, space: space, conversationId: conversationId, start: start) }
            return model
        } catch {
            startError = String(describing: error)
            await active?.stopRecording()
            active = nil
            return nil
        }
    }

    public func stopRecording() async {
        if isStarting { await withCheckedContinuation { stopWaiters.append($0) } }
        guard let model = active else { return }
        background.forEach { $0.cancel() }
        background.removeAll()
        model.answers?.stopAll()
        await model.stopRecording()
        // The streams' cost moved from the live estimate into the log when they
        // closed: read the log again, or the meter drops to the answers alone.
        await model.answers?.refreshLimit()
        model.afterCall = makeAfterCallModel(for: model.conversation, otherSideLabel: model.otherSideLabel)
    }

    /// The two automatic requests the spec allows, both skipped in «Record
    /// only»: warming the Haiku cache and refreshing the rolling summary.
    private func startBackgroundWork(model: ConversationModel, space: Space, conversationId: Int64, start: Date) {
        guard let answers else { return }
        background.append(Task { [weak model] in
            do {
                let context = try await answers.context(space, conversationId)
                try await CacheWarmer(provider: answers.provider, usage: answers.usage).warm(context: context, conversationId: conversationId)
            } catch {
                model?.report(.backgroundRequest(String(describing: error)))
            }
        })
        let summarizer = RollingSummarizer(
            writer: HaikuSummaryWriter(provider: answers.provider, usage: answers.usage, conversationId: conversationId),
            database: answers.database, conversationId: conversationId, recordingStart: start
        )
        background.append(Task { [weak model] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Budgets.summaryCheckInterval)
                    try await summarizer.refreshIfDue(now: Date())
                } catch is CancellationError {
                    return
                } catch {
                    model?.report(.backgroundRequest(String(describing: error)))
                }
            }
        })
    }

    /// Once ever, at the first recording. If settings cannot be read, the
    /// reminder shows again next time rather than never.
    private func remindToShareAWindow(_ model: ConversationModel) {
        guard let settings = answers?.settings else { return }
        do {
            var current = try settings.loadSettings()
            guard !current.shareWindowReminderShown else { return }
            model.report(.shareAWindow)
            current.shareWindowReminderShown = true
            try settings.saveSettings(current)
        } catch {
            model.report(.shareAWindow)
        }
    }

    /// Local and free, so it runs in «Record only» too.
    private func watchTheOtherSide(_ model: ConversationModel) {
        background.append(Task { [weak model] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: Budgets.otherSideSilenceCheckInterval)
                } catch {
                    return
                }
                model?.checkOtherSide(now: Date())
            }
        })
    }

    /// In the background, one by one, so recording never waits for a file.
    /// Not cancelled by «Stop»: a file the user chose is still added.
    private func attach(_ picked: [MaterialSource], to conversationId: Int64, model: ConversationModel) {
        guard !picked.isEmpty else { return }
        let adder = materials
        Task { [weak model] in
            for source in picked {
                do {
                    guard let adder else { throw IngestionError.unreadable("Materials cannot be added in this build.") }
                    _ = try await adder.add(source, owner: .conversation(conversationId))
                } catch {
                    model?.report(.materialNotAdded(name: source.displayName, reason: IngestionPipeline.describe(error)))
                }
            }
        }
    }

    /// Leaves the finished conversation's screen.
    public func closeConversation() {
        guard active?.isRecording != true else { return }
        active = nil
    }
}
