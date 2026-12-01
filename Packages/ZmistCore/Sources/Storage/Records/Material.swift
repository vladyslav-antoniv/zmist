import Foundation
import GRDB

public enum MaterialFormat: String, Codable, Sendable, CaseIterable {
    case pdf, docx, pptx, txt, markdown, csv, xlsx, image
    case pastedText = "pasted_text"
}

/// File mode (1.0 spec §3.5 «File modes»).
public enum FileMode: String, Codable, Sendable {
    case readsInFull = "reads_in_full"
    case searched
}

public enum MaterialStatus: String, Codable, Sendable {
    case processing, ready, failed
}

/// Who owns a material: a space, or one conversation.
public enum MaterialOwner: Sendable, Hashable {
    case space(Int64)
    case conversation(Int64)
}

/// A file or a pasted text (a row of `files`).
public struct Material: Sendable, Hashable, Identifiable, TableRecord, SnakeCaseRecord {
    public static let databaseTableName = "files"

    public var id: Int64?
    public var spaceId: Int64?
    public var conversationId: Int64?
    public var name: String
    public var format: MaterialFormat
    public var sha256: String
    public var byteCount: Int64
    /// Relative to the Zmist support folder.
    public var storedPath: String
    /// `nil` until counted with `count_tokens`.
    public var weightTokens: Int?
    public var mode: FileMode
    public var modeChosenByUser: Bool
    public var status: MaterialStatus
    /// The last pipeline step that finished (1.0 spec §3.3 «Pipeline»).
    public var completedStep: Int
    public var failure: String?
    public var addedAt: Date
    /// Rows of a CSV or XLSX source, header rows included; `nil` otherwise.
    public var tableRowCount: Int?

    public init(
        id: Int64? = nil,
        owner: MaterialOwner,
        name: String,
        format: MaterialFormat,
        sha256: String,
        byteCount: Int64,
        storedPath: String,
        weightTokens: Int? = nil,
        mode: FileMode = .searched,
        modeChosenByUser: Bool = false,
        status: MaterialStatus = .processing,
        completedStep: Int = 0,
        failure: String? = nil,
        addedAt: Date = Date(),
        tableRowCount: Int? = nil
    ) {
        self.id = id
        switch owner {
        case .space(let spaceId): self.spaceId = spaceId
        case .conversation(let conversationId): self.conversationId = conversationId
        }
        self.name = name
        self.format = format
        self.sha256 = sha256
        self.byteCount = byteCount
        self.storedPath = storedPath
        self.weightTokens = weightTokens
        self.mode = mode
        self.modeChosenByUser = modeChosenByUser
        self.status = status
        self.completedStep = completedStep
        self.failure = failure
        self.addedAt = addedAt
        self.tableRowCount = tableRowCount
    }

    /// The table had more rows than Zmist reads (1.0 spec §3.8).
    public var isTableCut: Bool {
        (tableRowCount ?? 0) > Budgets.tableMaxRows
    }

    public var owner: MaterialOwner? {
        if let spaceId { return .space(spaceId) }
        if let conversationId { return .conversation(conversationId) }
        return nil
    }
}
