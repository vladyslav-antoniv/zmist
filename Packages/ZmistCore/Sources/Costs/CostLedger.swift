import Foundation
import GRDB

/// The four rows of screen 15 «Costs».
public enum CostGroup: String, Sendable, CaseIterable {
    case transcription, quickAnswers, detailedAnswers, filePreparation

    static func group(of step: UsageStep) -> CostGroup {
        switch step {
        case .transcription: .transcription
        case .cacheWarm, .quickAnswer, .rollingSummary, .afterCallSummary: .quickAnswers
        case .pageSelection, .detailedAnswer: .detailedAnswers
        case .pageDescription, .fileMap: .filePreparation
        }
    }
}

public struct CostBreakdown: Sendable, Equatable {
    public struct Row: Sendable, Equatable {
        public var total: Money = .zero
        /// Answers counted (quick or detailed), or streams for transcription.
        public var count = 0
        public var audioMilliseconds: Int64 = 0
        public var models: Set<String> = []

        /// "≈8 cents each" on screen 15; `nil` when nothing was counted.
        public var averagePerAnswer: Money? {
            count > 0 ? Money(nanodollars: total.nanodollars / Int64(count)) : nil
        }
    }

    public var rows: [CostGroup: Row] = [:]

    public var total: Money { rows.values.reduce(.zero) { $0 + $1.total } }

    public func row(_ group: CostGroup) -> Row { rows[group] ?? Row() }

    static func from(_ entries: [UsageEntry]) -> CostBreakdown {
        var breakdown = CostBreakdown()
        for entry in entries {
            let group = CostGroup.group(of: entry.step)
            var row = breakdown.rows[group] ?? Row()
            row.total = row.total + entry.price
            row.audioMilliseconds += entry.audioMilliseconds
            if entry.step == .quickAnswer || entry.step == .detailedAnswer || entry.step == .transcription { row.count += 1 }
            if entry.step != .transcription { row.models.insert(entry.model) }
            breakdown.rows[group] = row
        }
        return breakdown
    }
}

/// Reads money spent from `usage_log`, the only source (1.0 spec §7.3).
public protocol CostLedger: Sendable {
    func breakdown(conversationId: Int64) async throws -> CostBreakdown
    func spent(from start: Date, to end: Date) async throws -> Money
}

public struct DatabaseCostLedger: CostLedger {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    /// The conversation's requests, and the preparation of its own files,
    /// which is logged against the file, not the conversation.
    public func breakdown(conversationId: Int64) async throws -> CostBreakdown {
        let entries = try await database.writer.read { db in
            try UsageEntry.fetchAll(db, sql: """
                SELECT * FROM usage_log WHERE conversation_id = ?
                   OR (conversation_id IS NULL AND file_id IN (SELECT id FROM files WHERE conversation_id = ?))
                """, arguments: [conversationId, conversationId])
        }
        return CostBreakdown.from(entries)
    }

    public func spent(from start: Date, to end: Date) async throws -> Money {
        let nanodollars = try await database.writer.read { db in
            try Int64.fetchOne(db, sql: "SELECT COALESCE(SUM(price_nanodollars), 0) FROM usage_log WHERE started_at >= ? AND started_at < ?",
                               arguments: [start, end]) ?? 0
        }
        return Money(nanodollars: nanodollars)
    }
}
