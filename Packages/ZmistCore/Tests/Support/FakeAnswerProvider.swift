import Foundation
@testable import ZmistCore

/// Answers each request from a script and remembers every request.
final class FakeAnswerProvider: AnswerProvider, @unchecked Sendable {
    enum Script {
        case answer(String, TokenUsage)
        case failure(ClaudeError)
        /// Streams the text, then waits until cancelled.
        case hang(String)
    }

    private let lock = NSLock()
    private var scripts: [Script]
    private var received: [ClaudeRequest] = []

    init(_ scripts: [Script]) {
        self.scripts = scripts
    }

    var requests: [ClaudeRequest] { lock.withLock { received } }

    func streamAnswer(_ request: ClaudeRequest) -> AsyncThrowingStream<AnswerEvent, Error> {
        let script: Script = lock.withLock {
            received.append(request)
            return scripts.isEmpty ? .failure(.overloaded) : scripts.removeFirst()
        }
        return AsyncThrowingStream { continuation in
            let task = Task {
                switch script {
                case .answer(let text, let usage):
                    continuation.yield(.text(text))
                    continuation.yield(.finished(stopReason: "end_turn", usage: usage, content: [.text(text)]))
                    continuation.finish()
                case .failure(let error):
                    continuation.finish(throwing: error)
                case .hang(let text):
                    continuation.yield(.text(text))
                    while !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_000_000) }
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
