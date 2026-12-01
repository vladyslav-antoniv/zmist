import Foundation
import GRDB

/// When the rolling summary is refreshed and what it folds in (1.0 spec §4.6).
/// The summary covers everything older than the quick answer's verbatim
/// window; answers send the summary plus the utterances after it.
public enum RollingSummarySchedule {
    public static func isDue(now: Date, lastRefresh: Date?, recordingStart: Date) -> Bool {
        let since = lastRefresh ?? recordingStart
        return now.timeIntervalSince(since) >= Budgets.rollingSummaryInterval.seconds
    }

    /// Utterances that left the verbatim window since the last refresh.
    public static func utterancesToFold(_ utterances: [StoredMessage], coveredUntil: Date?, now: Date) -> [StoredMessage] {
        let windowStart = now.addingTimeInterval(-Budgets.quickConversationWindow.seconds)
        return utterances.filter { utterance in
            guard utterance.kind == .utterance, utterance.endedAt <= windowStart else { return false }
            guard let coveredUntil else { return true }
            return utterance.endedAt > coveredUntil
        }
    }
}

/// Refreshes the summary of one conversation when it is due.
public actor RollingSummarizer {
    private let writer: any SummaryWriter
    private let database: AppDatabase
    private let conversationId: Int64
    private let recordingStart: Date
    private var lastRefresh: Date?
    private var isRunning = false

    public init(writer: any SummaryWriter, database: AppDatabase, conversationId: Int64, recordingStart: Date) {
        self.writer = writer
        self.database = database
        self.conversationId = conversationId
        self.recordingStart = recordingStart
    }

    /// Called on a timer. Does nothing when not due, or while a refresh runs.
    public func refreshIfDue(now: Date) async throws {
        guard !isRunning, RollingSummarySchedule.isDue(now: now, lastRefresh: lastRefresh, recordingStart: recordingStart) else {
            return
        }
        isRunning = true
        defer { isRunning = false }
        let conversationId = self.conversationId
        let (conversation, utterances) = try await database.writer.read { db in
            (
                try Conversation.fetchOne(db, key: conversationId),
                try StoredMessage.filter(Column("conversation_id") == conversationId).order(Column("started_at")).fetchAll(db)
            )
        }
        guard let conversation else { return }
        lastRefresh = now
        let fold = RollingSummarySchedule.utterancesToFold(utterances, coveredUntil: conversation.summaryCoversUntil, now: now)
        guard let coveredUntil = fold.last?.endedAt else { return }
        let summary = try await writer.writeSummary(previous: conversation.rollingSummary, utterances: fold)
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE conversations SET rolling_summary = ?, summary_covers_until = ? WHERE id = ?",
                arguments: [summary, coveredUntil, conversationId]
            )
        }
    }
}
