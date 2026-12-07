import Foundation
@testable import ZmistCore

/// A WebSocket whose server side is the test: it pushes replies and reads
/// what the client sent.
final class FakeWebSocketConnection: WebSocketConnection, @unchecked Sendable {
    let url: URL
    let headers: [String: String]
    private let lock = NSLock()
    private var queue: [WebSocketMessage] = []
    private var waiter: CheckedContinuation<WebSocketMessage, Error>?
    private var isClosed = false
    private var sendsFail = false
    private var sentMessages: [WebSocketMessage] = []
    var onSend: (@Sendable (WebSocketMessage, FakeWebSocketConnection) -> Void)?

    init(url: URL, headers: [String: String]) {
        self.url = url
        self.headers = headers
    }

    var sent: [WebSocketMessage] { lock.withLock { sentMessages } }
    var sentTexts: [String] {
        sent.compactMap { if case .text(let text) = $0 { return text } else { return nil } }
    }
    var sentAudio: [Data] {
        sent.compactMap { if case .binary(let data) = $0 { return data } else { return nil } }
    }
    var closed: Bool { lock.withLock { isClosed } }

    func send(_ message: WebSocketMessage) async throws {
        let handler: (@Sendable (WebSocketMessage, FakeWebSocketConnection) -> Void)? = try lock.withLock {
            guard !isClosed, !sendsFail else { throw WebSocketError.closed(code: 1006) }
            sentMessages.append(message)
            return onSend
        }
        handler?(message, self)
    }

    func receive() async throws -> WebSocketMessage {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if !queue.isEmpty {
                let next = queue.removeFirst()
                lock.unlock()
                continuation.resume(returning: next)
            } else if isClosed {
                lock.unlock()
                continuation.resume(throwing: WebSocketError.closed(code: 1006))
            } else {
                waiter = continuation
                lock.unlock()
            }
        }
    }

    /// The server sends a text message.
    func push(_ text: String) {
        lock.lock()
        if let waiter {
            self.waiter = nil
            lock.unlock()
            waiter.resume(returning: .text(text))
        } else {
            queue.append(.text(text))
            lock.unlock()
        }
    }

    /// The network drops: the next receive fails.
    func drop() {
        lock.lock()
        isClosed = true
        let pending = waiter
        waiter = nil
        lock.unlock()
        pending?.resume(throwing: WebSocketError.closed(code: 1006))
    }

    func abandon() { drop() }

    /// The connection died and nothing has noticed yet: the next send fails, a receive still waits.
    func failSends() {
        lock.withLock { sendsFail = true }
    }
}

final class FakeWebSocketConnector: WebSocketConnector, @unchecked Sendable {
    private let lock = NSLock()
    private var opened: [FakeWebSocketConnection] = []
    /// Runs on every new connection before it is returned, to script the server.
    var configure: (@Sendable (FakeWebSocketConnection, Int) -> Void)?
    var failingConnects = 0
    /// Awaited before a connection is made: a slow network the test controls.
    var beforeConnect: (@Sendable () async -> Void)?

    var connections: [FakeWebSocketConnection] { lock.withLock { opened } }

    func connect(to url: URL, headers: [String: String]) async throws -> any WebSocketConnection {
        await beforeConnect?()
        let connection = FakeWebSocketConnection(url: url, headers: headers)
        let index: Int = try lock.withLock {
            if failingConnects > 0 {
                failingConnects -= 1
                throw WebSocketError.failed("refused")
            }
            opened.append(connection)
            return opened.count - 1
        }
        configure?(connection, index)
        return connection
    }
}

/// A clock that moves only when the test says so.
final class ManualTimeSource: TimeSource, @unchecked Sendable {
    private struct Sleeper {
        let id: UUID
        let deadline: Duration
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var current: Duration = .zero
    private var sleepers: [Sleeper] = []

    func now() -> Duration { lock.withLock { current } }

    var sleeperCount: Int { lock.withLock { sleepers.count } }

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                sleepers.append(Sleeper(id: id, deadline: current + duration, continuation: continuation))
                lock.unlock()
            }
        } onCancel: {
            lock.lock()
            let index = sleepers.firstIndex { $0.id == id }
            let sleeper = index.map { sleepers.remove(at: $0) }
            lock.unlock()
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    func advance(by duration: Duration) {
        lock.lock()
        current += duration
        let due = sleepers.filter { $0.deadline <= current }
        sleepers.removeAll { $0.deadline <= current }
        lock.unlock()
        due.forEach { $0.continuation.resume() }
    }
}

/// Collects events from any thread.
final class EventLog<Event: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Event] = []

    func append(_ event: Event) { lock.withLock { items.append(event) } }
    var all: [Event] { lock.withLock { items } }
}
