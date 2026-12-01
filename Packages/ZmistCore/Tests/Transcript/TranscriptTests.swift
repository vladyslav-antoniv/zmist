import Foundation
import GRDB
import Testing
@testable import ZmistCore

private func word(_ text: String, _ startMs: Int, _ endMs: Int, final: Bool = true) -> SpeechToken {
    SpeechToken(text: text, start: .milliseconds(startMs), end: .milliseconds(endMs), isFinal: final)
}

private func stored(_ outputs: [UtteranceAssembler.Output]) -> [UtteranceAssembler.Output] {
    outputs.filter { if case .live = $0 { return false } else { return true } }
}

struct UtteranceAssemblerTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func provisionalWordsAreShownButNeverStored() {
        var assembler = UtteranceAssembler(recordingStart: start)
        let outputs = assembler.handle(.tokens(final: [word("А", 0, 100)], provisional: [word(" скільки", 120, 300, final: false)]), from: .them)
        #expect(outputs == [.live(LiveUtterance(speaker: .them, text: "А скільки", startedAt: start), channel: .them)])
        let closed = assembler.handle(.utteranceEnded, from: .them)
        #expect(stored(closed) == [.insert(FinalUtterance(speaker: .them, text: "А", start: .zero, end: .milliseconds(100)))])
    }

    @Test func sameChannelNeighborsWithinTheGapMerge() {
        var assembler = UtteranceAssembler(recordingStart: start)
        _ = assembler.handle(.tokens(final: [word("Перше", 0, 500)], provisional: []), from: .them)
        _ = assembler.handle(.utteranceEnded, from: .them)
        let gapMs = Int(Budgets.utteranceMergeGap.milliseconds)
        _ = assembler.handle(.tokens(final: [word("друге", 500 + gapMs, 900 + gapMs)], provisional: []), from: .them)
        let outputs = stored(assembler.handle(.utteranceEnded, from: .them))
        #expect(outputs == [.extendLast(FinalUtterance(speaker: .them, text: "Перше друге", start: .zero, end: .milliseconds(900 + gapMs)))])
    }

    @Test func neighborsFurtherApartThanTheGapStaySeparate() {
        var assembler = UtteranceAssembler(recordingStart: start)
        _ = assembler.handle(.tokens(final: [word("Перше", 0, 500)], provisional: []), from: .them)
        _ = assembler.handle(.utteranceEnded, from: .them)
        let late = 501 + Int(Budgets.utteranceMergeGap.milliseconds)
        _ = assembler.handle(.tokens(final: [word("друге", late, late + 300)], provisional: []), from: .them)
        let outputs = stored(assembler.handle(.utteranceEnded, from: .them))
        guard case .insert = outputs.first else {
            Issue.record("expected a new utterance, got \(outputs)")
            return
        }
    }

    @Test func theOtherSideInBetweenPreventsAMerge() {
        var assembler = UtteranceAssembler(recordingStart: start)
        _ = assembler.handle(.tokens(final: [word("Питання", 0, 500)], provisional: []), from: .them)
        _ = assembler.handle(.utteranceEnded, from: .them)
        _ = assembler.handle(.tokens(final: [word("Так", 600, 700)], provisional: []), from: .me)
        _ = assembler.handle(.utteranceEnded, from: .me)
        _ = assembler.handle(.tokens(final: [word("а ще", 800, 900)], provisional: []), from: .them)
        let outputs = stored(assembler.handle(.utteranceEnded, from: .them))
        #expect(outputs == [.insert(FinalUtterance(speaker: .them, text: "а ще", start: .milliseconds(800), end: .milliseconds(900)))])
    }

    @Test func closingAllStoresFinalWordsAndDropsGuesses() {
        var assembler = UtteranceAssembler(recordingStart: start)
        _ = assembler.handle(.tokens(final: [word("Останнє", 0, 400)], provisional: [word(" може", 450, 600, final: false)]), from: .me)
        #expect(stored(assembler.closeAll()) == [.insert(FinalUtterance(speaker: .me, text: "Останнє", start: .zero, end: .milliseconds(400)))])
    }
}

struct TranscriptRecorderTests {
    @Test func aCrashMidStreamLosesOnlyTheOpenUtterance() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("zmist.sqlite")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var conversationId: Int64 = 0
        do {
            let database = try AppDatabase.onDisk(at: url)
            conversationId = try await database.writer.write { db in
                var space = Space(name: "s", icon: .book)
                try space.insert(db)
                var conversation = Conversation(spaceId: space.id!, startedAt: start)
                try conversation.insert(db)
                return conversation.id!
            }
            let recorder = TranscriptRecorder(
                store: DatabaseUtteranceStore(database: database), conversationId: conversationId,
                recordingStart: start, reportFailure: { _ in }
            )
            var assembler = UtteranceAssembler(recordingStart: start)
            let script: [(SpeechEvent, Speaker)] = [
                (.tokens(final: [word("Перше питання", 0, 900)], provisional: []), .them),
                (.utteranceEnded, .them),
                (.tokens(final: [word("Відповідь", 5_000, 6_000)], provisional: []), .me),
                (.utteranceEnded, .me),
                (.tokens(final: [word("Відкрите", 9_000, 9_500)], provisional: [word(" речення", 9_600, 9_900, final: false)]), .them),
            ]
            for (event, channel) in script {
                for output in assembler.handle(event, from: channel) { await recorder.record(output) }
            }
            // The process dies here: no closeAll, no finish.
        }
        let reopened = try AppDatabase.onDisk(at: url)
        let id = conversationId
        let texts = try await reopened.writer.read { db in
            try StoredMessage.filter(Column("conversation_id") == id).order(Column("started_at")).fetchAll(db).map(\.text)
        }
        #expect(texts == ["Перше питання", "Відповідь"])
    }

    @Test func aMergedNeighborUpdatesTheStoredRow() async throws {
        let database = try AppDatabase.inMemory()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let conversationId = try await database.writer.write { db in
            var space = Space(name: "s", icon: .book)
            try space.insert(db)
            var conversation = Conversation(spaceId: space.id!, startedAt: start)
            try conversation.insert(db)
            return conversation.id!
        }
        let recorder = TranscriptRecorder(
            store: DatabaseUtteranceStore(database: database), conversationId: conversationId, recordingStart: start, reportFailure: { _ in }
        )
        await recorder.record(.insert(FinalUtterance(speaker: .them, text: "Перше", start: .zero, end: .seconds(1))))
        await recorder.record(.extendLast(FinalUtterance(speaker: .them, text: "Перше друге", start: .zero, end: .seconds(2))))
        let rows = try await database.writer.read { db in try StoredMessage.fetchAll(db) }
        #expect(rows.map(\.text) == ["Перше друге"])
        #expect(rows.first?.endedAt == start.addingTimeInterval(2))
    }

    @Test func aFailedWriteIsReportedAndTheNextOneStillHappens() async throws {
        struct FlakyStore: UtteranceStore {
            let failures = EventLog<String>()
            let written = EventLog<String>()
            func insertUtterance(_ message: StoredMessage) async throws -> Int64 {
                if message.text == "boom" { throw CancellationError() }
                written.append(message.text)
                return 1
            }
            func extendUtterance(id: Int64, text: String, endedAt: Date) async throws {}
        }
        let store = FlakyStore()
        let reported = EventLog<String>()
        let recorder = TranscriptRecorder(store: store, conversationId: 1, recordingStart: Date(), reportFailure: { reported.append("\($0)") })
        await recorder.record(.insert(FinalUtterance(speaker: .me, text: "boom", start: .zero, end: .seconds(1))))
        await recorder.record(.insert(FinalUtterance(speaker: .me, text: "ok", start: .seconds(5), end: .seconds(6))))
        #expect(reported.all.count == 1)
        #expect(store.written.all == ["ok"])
    }
}

struct RollingSummaryTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func utterance(endingAfter seconds: TimeInterval) -> StoredMessage {
        StoredMessage(
            conversationId: 1, kind: .utterance, speaker: .them, text: "\(Int(seconds))",
            startedAt: start.addingTimeInterval(seconds - 1), endedAt: start.addingTimeInterval(seconds)
        )
    }

    @Test func dueEveryTenMinutesNotOnEveryUtterance() {
        let interval = Budgets.rollingSummaryInterval.seconds
        #expect(!RollingSummarySchedule.isDue(now: start.addingTimeInterval(interval - 1), lastRefresh: nil, recordingStart: start))
        #expect(RollingSummarySchedule.isDue(now: start.addingTimeInterval(interval), lastRefresh: nil, recordingStart: start))
        #expect(!RollingSummarySchedule.isDue(now: start.addingTimeInterval(interval + 60), lastRefresh: start.addingTimeInterval(interval), recordingStart: start))
    }

    @Test func onlyWhatLeftTheVerbatimWindowAndWasNotFoldedBeforeIsFolded() {
        let now = start.addingTimeInterval(20 * 60)
        let utterances = [utterance(endingAfter: 60), utterance(endingAfter: 9 * 60), utterance(endingAfter: 12 * 60), utterance(endingAfter: 18 * 60)]
        let fold = RollingSummarySchedule.utterancesToFold(utterances, coveredUntil: start.addingTimeInterval(10 * 60), now: now)
        #expect(fold.map(\.text) == ["720"])
    }

    @Test func theSummarizerStoresTheSummaryAndHowFarItReaches() async throws {
        struct EchoWriter: SummaryWriter {
            func writeSummary(previous: String, utterances: [StoredMessage]) async throws -> String {
                previous + utterances.map(\.text).joined(separator: ",")
            }
        }
        let database = try AppDatabase.inMemory()
        let conversationId = try await database.writer.write { db in
            var space = Space(name: "s", icon: .book)
            try space.insert(db)
            var conversation = Conversation(spaceId: space.id!, startedAt: start)
            try conversation.insert(db)
            for seconds in [60.0, 7 * 60.0] {
                var row = StoredMessage(
                    conversationId: conversation.id!, kind: .utterance, speaker: .them, text: "\(Int(seconds))",
                    startedAt: start.addingTimeInterval(seconds - 1), endedAt: start.addingTimeInterval(seconds)
                )
                try row.insert(db)
            }
            return conversation.id!
        }
        let summarizer = RollingSummarizer(writer: EchoWriter(), database: database, conversationId: conversationId, recordingStart: start)
        try await summarizer.refreshIfDue(now: start.addingTimeInterval(10 * 60))
        let conversation = try await database.writer.read { db in try Conversation.fetchOne(db, key: conversationId) }
        #expect(conversation?.rollingSummary == "60")
        #expect(conversation?.summaryCoversUntil == start.addingTimeInterval(60))
    }
}
