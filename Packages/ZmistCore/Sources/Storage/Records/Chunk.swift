import GRDB

/// A ~400-token piece of one page in the search index (1.0 spec §3.7 «Search»).
public struct Chunk: Sendable, Hashable, Identifiable, TableRecord, SnakeCaseRecord {
    public static let databaseTableName = "chunks"

    public var id: Int64?
    public var pageId: Int64
    public var ordinal: Int
    /// `[file · section · p. N]`
    public var header: String
    public var text: String

    public init(id: Int64? = nil, pageId: Int64, ordinal: Int, header: String, text: String) {
        self.id = id
        self.pageId = pageId
        self.ordinal = ordinal
        self.header = header
        self.text = text
    }
}
