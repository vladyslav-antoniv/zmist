import GRDB

/// The unit of original content (1.0 spec §1.4 «Glossary»).
public struct Page: Sendable, Hashable, Identifiable, TableRecord, SnakeCaseRecord {
    public static let databaseTableName = "pages"

    public var id: Int64?
    public var fileId: Int64
    public var number: Int
    /// The heading the page sits under, for files with sections.
    public var section: String
    public var text: String
    public var isVisual: Bool
    /// Relative to the Zmist support folder.
    public var imagePath: String?
    public var description: String?
    public var weightTokens: Int?
    public var enabled: Bool

    public init(
        id: Int64? = nil,
        fileId: Int64,
        number: Int,
        section: String = "",
        text: String,
        isVisual: Bool = false,
        imagePath: String? = nil,
        description: String? = nil,
        weightTokens: Int? = nil,
        enabled: Bool = true
    ) {
        self.id = id
        self.fileId = fileId
        self.number = number
        self.section = section
        self.text = text
        self.isVisual = isVisual
        self.imagePath = imagePath
        self.description = description
        self.weightTokens = weightTokens
        self.enabled = enabled
    }

    public var tag: PageTag { PageTag(fileId: fileId, pageNumber: number) }
}
