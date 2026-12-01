import Foundation

/// What the user adds: a file from disk, or text pasted into Zmist.
public enum MaterialSource: Sendable, Equatable {
    case file(URL)
    case pastedText(name: String, text: String)

    public var displayName: String {
        switch self {
        case .file(let url): url.lastPathComponent
        case .pastedText(let name, _): name
        }
    }
}

/// One page as a format reader produced it, before anything is paid for.
public struct ExtractedPage: Sendable, Equatable {
    public let number: Int
    public let section: String
    public let text: String
    /// The picture of a page whose image is the page itself: a photo, a
    /// picture on a slide, a scan. PDF pages are rendered later, if visual.
    public let image: EncodedImage?

    public init(number: Int, section: String = "", text: String, image: EncodedImage? = nil) {
        self.number = number
        self.section = section
        self.text = text
        self.image = image
    }
}

public enum IngestionError: Error, Equatable, Sendable {
    /// Video, audio, archives, Keynote, Pages (1.0 spec §3.8): what to do instead.
    case unsupportedFormat(String)
    case passwordProtected
    case tooLarge(bytes: Int64)
    case spaceFull
    case unreadable(String)
    case empty
}

/// The steps of 1.0 spec §3.3 «Pipeline». A file's `completed_step` is the
/// last one finished, so processing resumes after a restart.
public enum IngestionStep: Int, Sendable, CaseIterable, Comparable {
    case copied = 1
    case registered
    case textExtracted
    case wordIndexed
    case visualPagesDetected
    case described
    case counted
    case mapped
    case embedded

    public static func < (lhs: IngestionStep, rhs: IngestionStep) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum AddOutcome: Sendable, Equatable {
    case added(fileId: Int64)
    /// The same bytes are already there: nothing was processed (§6.3).
    case alreadyPresent(fileId: Int64)
}

/// What a format reader found in a file.
public struct Extraction: Sendable, Equatable {
    public let pages: [ExtractedPage]
    /// Rows in the source table, header rows included, before the cut to
    /// `Budgets.tableMaxRows`; `nil` for a file that is not a table.
    public let tableRowCount: Int?

    public init(pages: [ExtractedPage], tableRowCount: Int? = nil) {
        self.pages = pages
        self.tableRowCount = tableRowCount
    }
}

/// Reads the pages of one format.
public protocol PageExtractor: Sendable {
    func extract(from url: URL) throws -> Extraction
}

/// Writes a 2–5 sentence description of a visual page, or transcribes a
/// scan verbatim. Haiku in the app.
public protocol PageDescriber: Sendable {
    func describe(page: ExtractedPage, image: EncodedImage, isScan: Bool, fileId: Int64) async throws -> String
}

/// Writes the two-level map of a file (1.0 spec §3.6). Haiku in the app.
public protocol MapWriter: Sendable {
    func writeMap(fileName: String, pages: [Page], fileId: Int64) async throws -> FileMap
}

/// Turns text into vectors for search. EmbeddingGemma through Core ML in
/// the app; a deterministic fake in tests.
public protocol Embedder: Sendable {
    var dimensions: Int { get }
    func embed(_ texts: [String]) async throws -> [[Float]]
}
