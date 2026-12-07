import Foundation
import GRDB
import Testing
@testable import ZmistCore

/// Materials that answer from memory and remember how they were asked.
final class RecordedMaterials: MaterialAnswerSource, @unchecked Sendable {
    private let lock = NSLock()
    private let selectionUsage: TokenUsage?
    private var widerFlags: [Bool] = []

    init(selectionUsage: TokenUsage?) {
        self.selectionUsage = selectionUsage
    }

    var wider: [Bool] { lock.withLock { widerFlags } }

    func context(space: Space, conversationId: Int64) async throws -> AnswerContext { AnswerContext(space: space) }
    func quickPages(question: String, space: Space, conversationId: Int64) async throws -> [ContentBlock] { [] }
    func detailedPages(question: String, window: ConversationWindow, callStart: Date, space: Space, conversationId: Int64,
                       reusedTags: [PageTag]?, wider: Bool) async throws -> DetailedPages {
        lock.withLock { widerFlags.append(wider) }
        return DetailedPages(blocks: [.text("⟦f1:1⟧ сторінка")], images: [], tags: [PageTag(fileId: 1, pageNumber: 1)],
                             selectionUsage: selectionUsage, selectionMilliseconds: 0)
    }
    func openPages(_ tags: [PageTag], space: Space, conversationId: Int64) async throws -> [ContentBlock] { [] }
    func searchPages(_ query: String, space: Space, conversationId: Int64) async throws -> [ContentBlock] { [] }
}

struct UnreadableWorkTools: WorkToolsSource {
    struct KeychainLocked: Error {}
    func servers(for space: Space) throws -> [MCPServer] { throw KeychainLocked() }
}

/// The database store, except that no answer can be saved.
struct AnswerRefusingStore: ConversationStore {
    struct DiskFull: Error {}
    let base: DatabaseConversationStore

    func startConversation(spaceId: Int64, topic: String, at start: Date, recordOnly: Bool) async throws -> Conversation {
        try await base.startConversation(spaceId: spaceId, topic: topic, at: start, recordOnly: recordOnly)
    }
    func endConversation(id: Int64, at end: Date) async throws { try await base.endConversation(id: id, at: end) }
    func messages(conversationId: Int64) async throws -> [StoredMessage] { try await base.messages(conversationId: conversationId) }
    func insertMessage(_ message: StoredMessage) async throws -> Int64 {
        guard message.kind != .quickAnswer, message.kind != .detailedAnswer else { throw DiskFull() }
        return try await base.insertMessage(message)
    }
    func conversation(id: Int64) async throws -> Conversation { try await base.conversation(id: id) }
    func insertAttachment(_ attachment: ZmistCore.Attachment) async throws -> Int64 { try await base.insertAttachment(attachment) }
    func markAttachment(_ id: Int64, usedBy messageId: Int64) async throws { try await base.markAttachment(id, usedBy: messageId) }
}

/// Every billed request reaches `usage_log`, and the answer flow does what
/// a live call needs around it.
@MainActor
struct AnswerBillingTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let usage = TokenUsage(inputTokens: 900, outputTokens: 30)
    private let selection = TokenUsage(inputTokens: 20_000, outputTokens: 12)

    private struct Setup {
        let database: AppDatabase
        let coordinator: AnswerCoordinator
        let provider: FakeAnswerProvider
    }

    private func setup(_ scripts: [FakeAnswerProvider.Script], materials: (any MaterialAnswerSource)? = nil,
                       workTools: (any WorkToolsSource)? = nil, refusesAnswers: Bool = false) async throws -> Setup {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "s", icon: .book, detailedModel: .sonnet))
        let base = DatabaseConversationStore(database: database)
        let conversation = try await base.startConversation(spaceId: space.id!, topic: "", at: start, recordOnly: false)
        let store: any ConversationStore = refusesAnswers ? AnswerRefusingStore(base: base) : base
        _ = try await database.writer.write { db in
            var row = StoredMessage(conversationId: conversation.id!, kind: .utterance, speaker: .them, text: "Яка напруга живлення схеми?",
                                    startedAt: start.addingTimeInterval(10), endedAt: start.addingTimeInterval(12))
            try row.insert(db)
        }
        let provider = FakeAnswerProvider(scripts)
        let now = start.addingTimeInterval(60)
        let coordinator = AnswerCoordinator(conversation: conversation, dependencies: AnswerDependencies(
            provider: provider, conversations: store, usage: DatabaseUsageRecorder(database: database),
            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(), context: { AnswerContext(space: space) },
            materials: materials, workTools: workTools, now: { now }
        ))
        return Setup(database: database, coordinator: coordinator, provider: provider)
    }

    private func usageSteps(_ s: Setup) async throws -> [UsageStep] {
        try await s.database.writer.read { db in try UsageEntry.order(Column("id")).fetchAll(db).map(\.step) }
    }

    @Test func aPageSelectionPaidBeforeAWorkToolFailureIsLogged() async throws {
        let s = try await setup([], materials: RecordedMaterials(selectionUsage: selection), workTools: UnreadableWorkTools())
        await s.coordinator.handle(KeyPress(kind: .detailed, origin: .hotkey))
        await waitUntilOnMain { s.coordinator.cards.first?.state != .streaming }
        #expect(s.coordinator.cards.first?.state == .failed(.storage(String(describing: UnreadableWorkTools.KeychainLocked()))))
        #expect(s.provider.requests.isEmpty)
        #expect(try await usageSteps(s) == [.pageSelection])
    }

    @Test func anAnswerThatCannotBeSavedIsStillLogged() async throws {
        let s = try await setup([.answer("Дванадцять вольт.", usage)], refusesAnswers: true)
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey))
        await waitUntilOnMain { s.coordinator.cards.first?.state != .streaming }
        #expect(s.coordinator.cards.first?.state == .failed(.storage(String(describing: AnswerRefusingStore.DiskFull()))))
        #expect(try await usageSteps(s) == [.quickAnswer])
    }

    @Test func tryAgainOnACutShortDetailedAnswerAsksTheSamePagesNotWider() async throws {
        let materials = RecordedMaterials(selectionUsage: nil)
        let s = try await setup([.ended("Живлення від", stopReason: "max_tokens", usage), .answer("Живлення від мережі.", usage)],
                                materials: materials)
        await s.coordinator.handle(KeyPress(kind: .detailed, origin: .hotkey))
        await waitUntilOnMain { s.coordinator.cards.first?.state == .finished }
        let cut = try #require(s.coordinator.cards.first)
        #expect(cut.isCutShort)
        await s.coordinator.tryAgain(cut)
        await waitUntilOnMain { s.coordinator.cards.count == 2 && s.coordinator.cards[1].state == .finished }
        #expect(materials.wider == [false, false])
    }

    @Test func twoQuickPressesInARowSendOneRequest() async throws {
        let s = try await setup([.answer("Так.", usage), .answer("Ще раз.", usage)])
        let first = Task { await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey)) }
        let second = Task { await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey)) }
        await first.value
        await second.value
        await waitUntilOnMain { s.coordinator.cards.last?.state == .finished }
        #expect(s.provider.requests.count == 1)
        #expect(s.coordinator.cards.count == 1)
    }

    @Test func anAnswerReadsTheRollingSummaryWrittenDuringTheCall() async throws {
        let s = try await setup([.answer("Так.", usage)])
        try await s.database.writer.write { db in
            try db.execute(sql: "UPDATE conversations SET rolling_summary = ?, summary_covers_until = ?",
                           arguments: ["Раніше говорили про корпус.", start.addingTimeInterval(5)])
        }
        await s.coordinator.handle(KeyPress(kind: .quick, origin: .hotkey))
        await waitUntilOnMain { s.coordinator.cards.first?.state == .finished }
        let request = try #require(s.provider.requests.first)
        let texts = request.messages.flatMap(\.content).compactMap { block -> String? in
            if case .text(let text, _, _) = block { return text } else { return nil }
        }
        #expect(texts.contains(Prompts.summaryHeader("Раніше говорили про корпус.")))
        #expect(request.system.allSatisfy { block in
            if case .text(let text, _, _) = block { return !text.contains("Раніше говорили про корпус.") } else { return true }
        })
    }
}
