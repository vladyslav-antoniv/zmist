import Foundation
import GRDB

/// Writes one `usage_log` row per paid request (1.0 spec §7.3).
public protocol UsageRecorder: Sendable {
    func recordUsage(_ entry: UsageEntry) async throws
}

public struct DatabaseUsageRecorder: UsageRecorder {
    private let database: AppDatabase

    public init(database: AppDatabase) {
        self.database = database
    }

    public func recordUsage(_ entry: UsageEntry) async throws {
        try await database.writer.write { db in
            var row = entry
            try row.insert(db)
        }
    }
}
