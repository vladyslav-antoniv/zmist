import Foundation
@testable import ZmistCore

/// Answers each request from a script and remembers every request.
final class FakeAnswerProvider: AnswerProvider, @unchecked Sendable {
    enum Script {
        case answer(String, TokenUsage)
        case failure(ClaudeError)
        /// Streams the text, then waits until cancelled.
        case hang(String)
        /// Asks for a tool.
        case tool(name: String, input: String, TokenUsage)
        /// Answers with a citation of a page.
        case cited(String, source: String, TokenUsage)
        /// Streams the text and ends with this `stop_reason`.
        case ended(String, stopReason: String, TokenUsage)
        /// Answers once the test advances the gate by a second; a stop meanwhile does not hurry it.
        case gated(ManualTimeSource, String, TokenUsage)
    }

    private let lock = NSLock()
    private var scripts: [Script]
    private var received: [ClaudeRequest] = []

    init(_ scripts: [Script]) {
        self.scripts = scripts
    }

    var requests: [ClaudeRequest] { lock.withLock { received } }

    func replaceScripts(_ next: [Script]) { lock.withLock { scripts = next } }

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
                case .tool(let name, let input, let usage):
                    continuation.yield(.finished(stopReason: "tool_use", usage: usage, content: [.toolUse(id: "tu", name: name, inputJSON: input)]))
                    continuation.finish()
                case .cited(let text, let source, let usage):
                    continuation.yield(.citation(Citation(source: source, title: "t", citedText: "c")))
                    continuation.yield(.text(text))
                    continuation.yield(.finished(stopReason: "end_turn", usage: usage, content: [.text(text)]))
                    continuation.finish()
                case .ended(let text, let stopReason, let usage):
                    if !text.isEmpty { continuation.yield(.text(text)) }
                    continuation.yield(.finished(stopReason: stopReason, usage: usage, content: [.text(text)]))
                    continuation.finish()
                case .gated(let gate, let text, let usage):
                    try? await gate.sleep(for: .seconds(1))
                    continuation.yield(.text(text))
                    continuation.yield(.finished(stopReason: "end_turn", usage: usage, content: [.text(text)]))
                    continuation.finish()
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
