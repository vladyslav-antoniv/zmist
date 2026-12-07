import CSQLiteVec
import Foundation
import GRDB

public enum AppDatabaseError: Error, Equatable, Sendable {
    case vectorExtensionFailed(String)
}

/// The one database Zmist keeps (1.0 spec §5.2 «Where things live»).
public final class AppDatabase: Sendable {
    public let writer: any DatabaseWriter

    init(_ writer: any DatabaseWriter) throws {
        self.writer = writer
        var migrator = DatabaseMigrator()
        Schema.registerMigrations(in: &migrator)
        try migrator.migrate(writer)
    }

    public static func onDisk(at url: URL) throws -> AppDatabase {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        return try AppDatabase(DatabasePool(path: url.path, configuration: makeConfiguration()))
    }

    public static func inMemory() throws -> AppDatabase {
        try AppDatabase(DatabaseQueue(configuration: makeConfiguration()))
    }

    private static func makeConfiguration() -> Configuration {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        configuration.prepareDatabase { db in
            var message: UnsafeMutablePointer<CChar>?
            let status = sqlite3_vec_init(db.sqliteConnection, &message, nil)
            guard status == SQLITE_OK else {
                let reason = message.map { String(cString: $0) } ?? "status \(status)"
                sqlite3_free(message)
                throw AppDatabaseError.vectorExtensionFailed(reason)
            }
        }
        return configuration
    }
}
