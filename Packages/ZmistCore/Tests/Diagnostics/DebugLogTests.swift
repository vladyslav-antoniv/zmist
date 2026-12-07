import Foundation
import Testing
@testable import ZmistCore

struct DebugLogTests {
    private func log(lines: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zmist-log-\(UUID().uuidString).log")
        let text = (1...lines).map { String(format: "line %06d %@\n", $0, String(repeating: "x", count: 80)) }.joined()
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func aLogOverTheLimitKeepsItsNewestLinesWhole() throws {
        let url = try log(lines: 1_000)
        defer { try? FileManager.default.removeItem(at: url) }
        try DebugLog.trim(url, above: 50_000, keeping: 10_000)
        let kept = try String(contentsOf: url, encoding: .utf8)
        #expect(kept.utf8.count <= 10_000)
        #expect(kept.hasPrefix("line "))
        #expect(kept.hasSuffix(String(format: "line %06d %@\n", 1_000, String(repeating: "x", count: 80))))
    }

    @Test func aLogUnderTheLimitIsLeftAlone() throws {
        let url = try log(lines: 300)
        defer { try? FileManager.default.removeItem(at: url) }
        let before = try Data(contentsOf: url)
        try DebugLog.trim(url, above: 50_000, keeping: 10_000)
        #expect(try Data(contentsOf: url) == before)
    }

    @Test func noLogIsNotAnError() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("zmist-log-\(UUID().uuidString).log")
        try DebugLog.trim(url, above: 50_000, keeping: 10_000)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}
