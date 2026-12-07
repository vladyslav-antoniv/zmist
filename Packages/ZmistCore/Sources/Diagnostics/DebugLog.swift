import Foundation

/// A plain-text log at `~/Library/Logs/Zmist/zmist.log`: what a live run did,
/// for finding a fault nobody can see on screen. It holds counts, formats and
/// errors — never a word of the conversation and never a key.
public enum DebugLog {
    private static let queue = DispatchQueue(label: "zmist.debug-log")
    private static let url: URL? = {
        guard let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else { return nil }
        let folder = library.appendingPathComponent("Logs/Zmist", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("zmist.log")
    }()

    /// At launch: a log over `Budgets.debugLogMaxBytes` keeps its newest
    /// `Budgets.debugLogKeptBytes`, from the start of a line.
    public static func trimAtLaunch() {
        guard let url else { return }
        queue.sync {
            do {
                try trim(url, above: Budgets.debugLogMaxBytes, keeping: Budgets.debugLogKeptBytes)
            } catch {
                write("debug log: could not trim: \(error)")
            }
        }
    }

    static func trim(_ url: URL, above maxBytes: Int, keeping keptBytes: Int) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        guard let size, size > maxBytes else { return }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(size - keptBytes))
        let tail = try handle.readToEnd() ?? Data()
        let firstLine = tail.firstIndex(of: UInt8(ascii: "\n")).map { tail.index(after: $0) } ?? tail.startIndex
        try Data(tail[firstLine...]).write(to: url, options: .atomic)
    }

    public static func write(_ message: String) {
        let line = "\(Date().formatted(.iso8601)) \(message)\n"
        queue.async {
            guard let url else { return }
            let data = Data(line.utf8)
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: url)
            }
        }
    }
}
