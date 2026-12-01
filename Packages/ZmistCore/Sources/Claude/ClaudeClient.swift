import Foundation

/// `AnswerProvider` and `TokenCounter` on the Messages API, over `HTTPTransport`.
public struct ClaudeClient: AnswerProvider, TokenCounter {
    private let vault: any KeyVault
    private let transport: any HTTPTransport
    private let time: any TimeSource

    public init(vault: any KeyVault, transport: any HTTPTransport, time: any TimeSource = ContinuousTimeSource()) {
        self.vault = vault
        self.transport = transport
        self.time = time
    }

    public func streamAnswer(_ request: ClaudeRequest) -> AsyncThrowingStream<AnswerEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try RequestGuard.check(request)
                    let key = try apiKey()
                    if request.purpose == .cacheWarm {
                        continuation.yield(try await warm(request, key: key))
                    } else {
                        try await streamWithRetry(request, key: key, into: continuation)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func countTokens(_ request: ClaudeRequest) async throws -> Int {
        let key = try apiKey()
        let urlRequest = makeRequest(ClaudeEndpoints.countTokens, key: key, body: try ClaudeRequestEncoder.countBody(for: request), for: request)
        let (data, response) = try await send(urlRequest)
        guard response.statusCode == 200 else { throw ClaudeErrorMapping.error(status: response.statusCode, body: data) }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let count = object["input_tokens"] as? Int else {
            throw ClaudeError.malformedResponse("count_tokens without input_tokens")
        }
        return count
    }

    private func apiKey() throws -> String {
        guard let key = try vault.readSecret(.claudeAPIKey) else { throw ClaudeError.missingKey }
        return key
    }

    /// One automatic retry, and only while no text reached the user: a retry
    /// after that would repeat words (1.0 spec §6.3 «Model overloaded»).
    private func streamWithRetry(_ request: ClaudeRequest, key: String, into continuation: AsyncThrowingStream<AnswerEvent, Error>.Continuation) async throws {
        var attempt = 0
        while true {
            var decoder = ClaudeStreamDecoder(model: request.model)
            do {
                try await streamOnce(request, key: key, decoder: &decoder, into: continuation)
                return
            } catch let error as ClaudeError where error.isRetryable && !decoder.emittedText && attempt < Budgets.automaticRetries {
                attempt += 1
                try await time.sleep(for: Budgets.automaticRetryDelay)
            }
        }
    }

    private func streamOnce(
        _ request: ClaudeRequest, key: String, decoder: inout ClaudeStreamDecoder,
        into continuation: AsyncThrowingStream<AnswerEvent, Error>.Continuation
    ) async throws {
        let urlRequest = makeRequest(ClaudeEndpoints.messages, key: key, body: try ClaudeRequestEncoder.body(for: request, stream: true), for: request)
        let (response, lines): (HTTPURLResponse, AsyncThrowingStream<String, Error>)
        do {
            (response, lines) = try await transport.streamLines(urlRequest)
        } catch let error as HTTPTransportError {
            throw ClaudeError.unreachable(String(describing: error))
        }
        guard response.statusCode == 200 else {
            var body = ""
            for try await line in lines { body += line }
            throw ClaudeErrorMapping.error(status: response.statusCode, body: Data(body.utf8))
        }
        var finished = false
        do {
            for try await line in lines {
                for event in try decoder.consume(line: line) {
                    if case .finished = event { finished = true }
                    continuation.yield(event)
                }
            }
        } catch let error as ClaudeError {
            throw error
        } catch {
            throw ClaudeError.unreachable(String(describing: error))
        }
        guard finished else { throw ClaudeError.unreachable("stream ended before message_stop") }
    }

    /// `max_tokens: 0`, not streamed: writes the cache and returns its usage.
    private func warm(_ request: ClaudeRequest, key: String) async throws -> AnswerEvent {
        let urlRequest = makeRequest(ClaudeEndpoints.messages, key: key, body: try ClaudeRequestEncoder.body(for: request, stream: false), for: request)
        let (data, response) = try await send(urlRequest)
        guard response.statusCode == 200 else { throw ClaudeErrorMapping.error(status: response.statusCode, body: data) }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = object["usage"] as? [String: Any] else { throw ClaudeError.usageMissing }
        return .finished(stopReason: object["stop_reason"] as? String ?? "", usage: ClaudeStreamDecoder.usage(from: raw, merging: nil), content: [])
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await transport.send(request)
        } catch let error as HTTPTransportError {
            throw ClaudeError.unreachable(String(describing: error))
        }
    }

    private func makeRequest(_ url: URL, key: String, body: Data, for claudeRequest: ClaudeRequest) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(ClaudeEndpoints.apiVersion, forHTTPHeaderField: "anthropic-version")
        if !claudeRequest.mcpServers.isEmpty { request.setValue(ClaudeEndpoints.mcpConnectorBeta, forHTTPHeaderField: "anthropic-beta") }
        return request
    }
}
