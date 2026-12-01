import Foundation
import GRDB
import Testing
@testable import ZmistCore

struct ConversationHistoryTests {
    private struct Setup {
        let history: ConversationHistory
        let database: AppDatabase
        let folders: MaterialFolders
        let pipeline: IngestionPipeline
        let spaceId: Int64
    }

    private func setup() async throws -> Setup {
        let (pipeline, database, _, folders) = try PipelineHarness.make()
        let spaceId = try await PipelineHarness.space(database)
        return Setup(history: ConversationHistory(database: database, folders: folders, materials: pipeline),
                     database: database, folders: folders, pipeline: pipeline, spaceId: spaceId)
    }

    @discardableResult
    private func conversation(_ s: Setup, topic: String, at start: Date, minutes: Double?,
                              lines: [(MessageKind, String)], cost: Money = .zero) async throws -> Int64 {
        let store = DatabaseConversationStore(database: s.database)
        let id = try #require(try await store.startConversation(spaceId: s.spaceId, topic: topic, at: start, recordOnly: false).id)
        for (index, line) in lines.enumerated() {
            let at = start.addingTimeInterval(Double(index))
            _ = try await store.insertMessage(StoredMessage(conversationId: id, kind: line.0, speaker: line.0 == .utterance ? .them : nil,
                                                            text: line.1, startedAt: at, endedAt: at))
        }
        if let minutes { try await store.endConversation(id: id, at: start.addingTimeInterval(minutes * 60)) }
        if cost > .zero {
            try await DatabaseUsageRecorder(database: s.database).recordUsage(UsageEntry(
                conversationId: id, step: .transcription, model: "stt-rt-v6", startedAt: start, durationMilliseconds: 1, price: cost))
        }
        return id
    }

    @Test func rowsCarryCountsMinutesAndTheLoggedCost() async throws {
        let s = try await setup()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try await conversation(s, topic: "Захист курсового", at: start, minutes: 47,
                               lines: [(.utterance, "Питання?"), (.quickAnswer, "Відповідь."), (.utterance, "Ще одне?")], cost: .dollars(0.68))
        let row = try #require(try await s.history.rows(spaceId: s.spaceId).first)
        #expect(row.utteranceCount == 2)
        #expect(row.answerCount == 1)
        #expect(row.duration == .seconds(47 * 60))
        #expect(row.cost == .dollars(0.68))
    }

    @Test func anUnfinishedConversationHasNoDurationRatherThanZero() async throws {
        let s = try await setup()
        try await conversation(s, topic: "Йде зараз", at: Date(), minutes: nil, lines: [])
        #expect(try await s.history.rows(spaceId: s.spaceId).first?.duration == nil)
    }

    @Test func searchFindsAWordInAnotherCaseFormInsideMessagesAndAnswers() async throws {
        let s = try await setup()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        try await conversation(s, topic: "Консультація", at: start, minutes: 10, lines: [(.utterance, "Почнімо із захисту плати від вологи.")])
        try await conversation(s, topic: "Лекція", at: start.addingTimeInterval(3_600), minutes: 10,
                               lines: [(.detailedAnswer, "Акумулятора вистачить на чотири місяці.")])
        try await conversation(s, topic: "Інше", at: start.addingTimeInterval(7_200), minutes: 10, lines: [(.utterance, "Про таймери.")])
        #expect(try await s.history.rows(spaceId: s.spaceId, matching: "Захист").map(\.conversation.topic) == ["Консультація"])
        #expect(try await s.history.rows(spaceId: s.spaceId, matching: "акумулятор").map(\.conversation.topic) == ["Лекція"])
        #expect(try await s.history.rows(spaceId: s.spaceId, matching: "акумулятором").map(\.conversation.topic) == ["Лекція"])
        #expect(try await s.history.rows(spaceId: s.spaceId, matching: "захист вологи").map(\.conversation.topic) == ["Консультація"])
        #expect(try await s.history.rows(spaceId: s.spaceId, matching: "захист таймери").isEmpty)
        #expect(try await s.history.rows(spaceId: s.spaceId).count == 3)
    }

    @Test func deletingRemovesItsFilesAndScreenshotsButKeepsTheCostLog() async throws {
        let s = try await setup()
        let id = try await conversation(s, topic: "Захист", at: Date(), minutes: 5, lines: [(.utterance, "Так.")], cost: .dollars(0.10))
        let pdf = try FixtureFactory.pdf([.init(text: FixtureFactory.prose(1))], in: try FixtureFactory.folder())
        guard case .added(let fileId) = try await s.pipeline.add(.file(pdf), owner: .conversation(id)) else {
            Issue.record("the file should be added")
            return
        }
        let copy = try #require(try await s.database.writer.read { db in try Material.fetchOne(db, key: fileId)?.storedPath })
        let shot = "shots/\(id)-test.jpg"
        try s.folders.write(Data([1, 2, 3]), to: shot)
        _ = try await DatabaseConversationStore(database: s.database).insertAttachment(
            Attachment(conversationId: id, kind: .screenshot, path: shot, pixelWidth: 10, pixelHeight: 10))

        try await s.history.delete(conversationId: id)

        #expect(!FileManager.default.fileExists(atPath: s.folders.url(copy).path))
        #expect(!FileManager.default.fileExists(atPath: s.folders.url(shot).path))
        let (conversations, files, usage) = try await s.database.writer.read { db in
            (try Conversation.fetchCount(db), try Material.fetchCount(db), try UsageEntry.fetchAll(db))
        }
        #expect(conversations == 0)
        #expect(files == 0)
        #expect(usage.map(\.price) == [.dollars(0.10)])
    }
}
