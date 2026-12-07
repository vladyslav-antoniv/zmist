import Foundation
@testable import ZmistCore

/// Answers each request from a script, in order, and remembers what was sent.
final class FakeHTTPTransport: HTTPTransport, @unchecked Sendable {
    enum Reply {
        case body(status: Int, Data)
        case lines(status: Int, [String])
        case failure(Error)
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private(set) var sentRequests: [URLRequest] = []

    init(_ replies: [Reply]) {
        self.replies = replies
    }

    var requests: [URLRequest] { lock.withLock { sentRequests } }

    private func nextReply(for request: URLRequest) -> Reply {
        lock.withLock {
            sentRequests.append(request)
            return replies.isEmpty ? .failure(HTTPTransportError.unreachable("no scripted reply")) : replies.removeFirst()
        }
    }

    private static func response(_ request: URLRequest, _ status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        switch nextReply(for: request) {
        case .body(let status, let data): return (data, Self.response(request, status))
        case .lines(let status, let lines): return (Data(lines.joined(separator: "\n").utf8), Self.response(request, status))
        case .failure(let error): throw error
        }
    }

    func streamLines(_ request: URLRequest) async throws -> (HTTPURLResponse, AsyncThrowingStream<String, Error>) {
        switch nextReply(for: request) {
        case .body(let status, let data):
            let text = String(decoding: data, as: UTF8.self)
            return (Self.response(request, status), Self.stream(text.components(separatedBy: "\n")))
        case .lines(let status, let lines):
            return (Self.response(request, status), Self.stream(lines))
        case .failure(let error):
            throw error
        }
    }

    private static func stream(_ lines: [String]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            for line in lines { continuation.yield(line) }
            continuation.finish()
        }
    }
}

/// A key checker that answers from a table and can be held mid-check.
final class ScriptedKeyChecker: KeyChecker, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [String: KeyCheckResult]
    private var calls = 0
    private var gate: CheckedContinuation<Void, Never>?
    private let holds: Bool

    init(_ results: [String: KeyCheckResult], holdsUntilReleased: Bool = false) {
        self.results = results
        self.holds = holdsUntilReleased
    }

    var callCount: Int { lock.withLock { calls } }

    func release() {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            defer { gate = nil }
            return gate
        }
        continuation?.resume()
    }

    var isHolding: Bool { lock.withLock { gate != nil } }

    func checkKey(_ key: String, for kind: SecretKind) async -> KeyCheckResult {
        lock.withLock { calls += 1 }
        if holds {
            await withCheckedContinuation { continuation in
                lock.withLock { gate = continuation }
            }
        }
        return lock.withLock { results[key] ?? .invalid }
    }
}

/// Polls until a condition holds, so a test can act while a task is suspended.
func waitUntil(_ condition: @Sendable () -> Bool) async {
    for _ in 0..<1_000 where !condition() {
        await Task.yield()
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
}

/// `waitUntil` for conditions that read main-actor state.
@MainActor
func waitUntilOnMain(_ condition: @MainActor () -> Bool) async {
    for _ in 0..<1_000 where !condition() {
        try? await Task.sleep(nanoseconds: 1_000_000)
    }
}
