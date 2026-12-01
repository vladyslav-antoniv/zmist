import Foundation
import GRDB

/// A container of materials and settings (1.0 spec §1.3 «Spaces»).
public struct Space: Codable, Sendable, Hashable, Identifiable, TableRecord, SnakeCaseRecord {
    public static let databaseTableName = "spaces"

    public var id: Int64?
    public var name: String
    public var icon: SpaceIcon
    public var description: String
    public var aboutMe: String
    public var detailedModel: DetailedModel
    public var pregenerate: Bool
    public var recordOnlyByDefault: Bool
    public var workTools: Bool
    public var createdAt: Date

    public init(
        id: Int64? = nil,
        name: String,
        icon: SpaceIcon,
        description: String = "",
        aboutMe: String = "",
        detailedModel: DetailedModel = .opus,
        pregenerate: Bool = false,
        recordOnlyByDefault: Bool = false,
        workTools: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.description = description
        self.aboutMe = aboutMe
        self.detailedModel = detailedModel
        self.pregenerate = pregenerate
        self.recordOnlyByDefault = recordOnlyByDefault
        self.workTools = workTools
        self.createdAt = createdAt
    }
}

/// The five icons of screen 4 «Space settings».
public enum SpaceIcon: String, Codable, Sendable, CaseIterable {
    case book, briefcase, chat, star, code

    public var systemImage: String {
        switch self {
        case .book: "book.closed"
        case .briefcase: "briefcase"
        case .chat: "bubble.left"
        case .star: "star"
        case .code: "chevron.left.forwardslash.chevron.right"
        }
    }
}
