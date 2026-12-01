/// A pointer to one page: `f1:12` is page 12 of file 1. Models read and
/// write pages in this form (1.0 spec §4.2 «Page selection»).
public struct PageTag: Codable, Sendable, Hashable, Comparable, CustomStringConvertible {
    public let fileId: Int64
    public let pageNumber: Int

    public init(fileId: Int64, pageNumber: Int) {
        self.fileId = fileId
        self.pageNumber = pageNumber
    }

    public var description: String { "f\(fileId):\(pageNumber)" }

    public static func < (lhs: PageTag, rhs: PageTag) -> Bool {
        (lhs.fileId, lhs.pageNumber) < (rhs.fileId, rhs.pageNumber)
    }
}
