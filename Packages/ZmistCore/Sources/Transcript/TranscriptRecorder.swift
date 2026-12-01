import Foundation
import GRDB

/// Writes each utterance the moment it is final (CLAUDE.md «Core
/// guardrails»: a crash loses at most the open utterance). A failed write is
/// reported and the recording goes on.
public actor TranscriptRecorder {
    private let store: any UtteranceStore
    private let conversationId: Int64
    private let recordingStart: Date
    private var lastRowId: Int64?
    private let reportFailure: @Sendable (Error) -> Void

    public init(
        store: any UtteranceStore,
        conversationId: Int64,
        recordingStart: Date,
        reportFailure: @escaping @Sendable (Error) -> Void
    ) {
        self.store = store
        self.conversationId = conversationId
        self.recordingStart = recordingStart
        self.reportFailure = reportFailure
    }

    public func record(_ output: UtteranceAssembler.Output) async {
        do {
            switch output {
            case .insert(let utterance):
                lastRowId = try await store.insertUtterance(row(for: utterance))
            case .extendLast(let utterance):
                if let lastRowId {
                    try await store.extendUtterance(id: lastRowId, text: utterance.text, endedAt: date(utterance.end))
                } else {
                    lastRowId = try await store.insertUtterance(row(for: utterance))
                }
            case .live:
                return
            }
        } catch {
            reportFailure(error)
        }
    }

    private func row(for utterance: FinalUtterance) -> StoredMessage {
        StoredMessage(
            conversationId: conversationId, kind: .utterance, speaker: utterance.speaker, text: utterance.text,
            startedAt: date(utterance.start), endedAt: date(utterance.end)
        )
    }

    private func date(_ offset: Duration) -> Date {
        recordingStart.addingTimeInterval(offset.seconds)
    }
}

public struct DatabaseUtteranceStore: UtteranceStore {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func insertUtterance(_ message: StoredMessage) async throws -> Int64 {
        try await database.writer.write { db in
            var row = message
            try row.insert(db)
            guard let id = row.id else { throw DatabaseError(message: "inserted utterance has no id") }
            return id
        }
    }

    public func extendUtterance(id: Int64, text: String, endedAt: Date) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: "UPDATE messages SET text = ?, ended_at = ? WHERE id = ? AND kind = 'utterance'",
                arguments: [text, endedAt, id]
            )
        }
    }
}
