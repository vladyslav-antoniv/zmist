import Foundation
import GRDB

/// The map Haiku wrote for one file (1.0 spec §3.6 «Map»).
public struct FileMap: Codable, Sendable, Hashable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "maps"
    public static var databaseColumnDecodingStrategy: DatabaseColumnDecodingStrategy { .convertFromSnakeCase }
    public static var databaseColumnEncodingStrategy: DatabaseColumnEncodingStrategy { .convertToSnakeCase }

    public var fileId: Int64
    public var fileLine: String
    /// One line per section, newline-separated.
    public var sectionLines: String
    /// One line per page, newline-separated.
    public var pageLines: String
    public var writtenAt: Date

    public init(fileId: Int64, fileLine: String, sectionLines: String, pageLines: String, writtenAt: Date = Date()) {
        self.fileId = fileId
        self.fileLine = fileLine
        self.sectionLines = sectionLines
        self.pageLines = pageLines
        self.writtenAt = writtenAt
    }
}
