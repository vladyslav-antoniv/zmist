import Foundation

/// Where copies of originals and page images live (1.0 spec §5.2). Paths in
/// the database are relative to `root`.
public struct MaterialFolders: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    func url(_ relative: String) -> URL { root.appendingPathComponent(relative) }

    func copyPath(sha256: String, extension ext: String) -> String { "files/\(sha256).\(ext)" }
    func pageImagePath(fileId: Int64, page: Int) -> String { "pages/\(fileId)-\(page).jpg" }

    func write(_ data: Data, to relative: String) throws {
        let target = url(relative)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
    }

    /// Removes a file if it is there; a missing file is not an error.
    func remove(_ relative: String) throws {
        let target = url(relative)
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        try FileManager.default.removeItem(at: target)
    }
}
