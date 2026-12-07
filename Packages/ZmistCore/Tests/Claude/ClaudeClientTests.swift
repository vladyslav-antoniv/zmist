import Foundation
import Testing
@testable import ZmistCore

enum SSE {
    static func start(input: Int = 900, cacheRead: Int = 0, write5m: Int = 0, write1h: Int = 0) -> String {
        #"data: {"type":"message_start","message":{"id":"msg_1","usage":{"input_tokens":\#(input),"cache_creation_input_tokens":\#(write5m + write1h),"cache_read_input_tokens":\#(cacheRead),"cache_creation":{"ephemeral_5m_input_tokens":\#(write5m),"ephemeral_1h_input_tokens":\#(write1h)},"output_tokens":1}}}"#
    }
    static func text(_ text: String, index: Int = 0) -> [String] {
        [#"data: {"type":"content_block_start","index":\#(index),"content_block":{"type":"text","text":""}}"#,
         #"data: {"type":"content_block_delta","index":\#(index),"delta":{"type":"text_delta","text":"\#(text)"}}"#,
         #"data: {"type":"content_block_stop","index":\#(index)}"#]
    }
    static func end(output: Int = 40, reason: String = "end_turn") -> [String] {
        [#"data: {"type":"message_delta","delta":{"stop_reason":"\#(reason)"},"usage":{"output_tokens":\#(output)}}"#,
         #"data: {"type":"message_stop"}"#]
    }
    static func answer(_ text: String, model: String = "") -> [String] {
        [start()] + Self.text(text) + end()
    }
}

struct RequestGuardTests {
    private func detailed(_ system: [ContentBlock], messages: [ClaudeMessage] = []) -> ClaudeRequest {
        ClaudeRequest(purpose: .detailedAnswer, model: .opus, maxTokens: Budgets.detailedAnswerMaxTokens(for: .opus), system: system,
                      messages: messages.isEmpty ? [ClaudeMessage(role: .user, content: [.text("q")])] : messages)
    }

    @Test func aDetailedRequestWithABreakpointAnywhereIsRefused() {
        #expect(throws: ClaudeRequestRefusal.cacheOnDetailedModel) {
            try RequestGuard.check(detailed([.text("a")], messages: [ClaudeMessage(role: .user, content: [.text("q", cache: CacheBreakpoint())])]))
        }
        #expect(throws: ClaudeRequestRefusal.cacheOnDetailedModel) {
            try RequestGuard.check(detailed([.text("a", cache: CacheBreakpoint())]))
        }
    }

    @Test func aHaikuRequestAboveTheCeilingIsRefusedBeforeSending() async throws {
        let pages = ContentBlock.text("x", weight: .counted(Budgets.haikuMaxInputTokens), cache: CacheBreakpoint())
        let request = ClaudeRequest(purpose: .quickAnswer, model: .haiku, maxTokens: 120, system: [pages],
                                    messages: [ClaudeMessage(role: .user, content: [.text("питання")])])
        #expect(throws: ClaudeRequestRefusal.self) { try RequestGuard.check(request) }
        let transport = FakeHTTPTransport([])
        let client = ClaudeClient(vault: InMemoryKeyVault(secrets: [.claudeAPIKey: "k"]), transport: transport)
        let stream = client.streamAnswer(request)
        let refused = await #expect(throws: ClaudeRequestRefusal.self) { for try await _ in stream {} }
        #expect(refused != nil)
        #expect(transport.requests.isEmpty)
    }

    @Test func countedWeightsAreUsedWhereKnownNotTheCharacterEstimate() {
        let request = ClaudeRequest(purpose: .quickAnswer, model: .haiku, maxTokens: 120,
                                    system: [.text(String(repeating: "ї", count: 150_000), weight: .counted(60_000))], messages: [])
        #expect(RequestGuard.estimatedInputTokens(request) == 60_000)
    }
}

struct ClaudeRequestEncoderTests {
    @Test func noDetailedRequestEverContainsCacheControl() throws {
        let request = ClaudeRequest(
            purpose: .detailedAnswer, model: .sonnet, maxTokens: 600,
            system: [.text("instruction"), .text("space")],
            messages: [ClaudeMessage(role: .user, content: [
                .searchResult(source: "zmist://f1/15", title: "Note, p. 15", text: "page", weight: .counted(500)),
                .image(jpeg: Data([1, 2, 3]), pixelWidth: 10, pixelHeight: 10), .text("question"),
            ])]
        )
        let json = String(decoding: try ClaudeRequestEncoder.body(for: request, stream: true), as: UTF8.self)
        #expect(!json.contains("cache_control"))
        #expect(json.contains(#""citations":{"enabled":true}"#))
        #expect(json.contains(#""thinking":{"type":"between_tools"}"#))
        #expect(!json.contains("temperature"))
    }

    @Test func haikuBreakpointsCarryTheOneHourTTLAndThinkingIsOff() throws {
        let request = ClaudeRequest(purpose: .quickAnswer, model: .haiku, maxTokens: 120,
                                    system: [.text("prefix", cache: CacheBreakpoint())], messages: [ClaudeMessage(role: .user, content: [.text("q")])])
        let json = String(decoding: try ClaudeRequestEncoder.body(for: request, stream: true), as: UTF8.self)
        #expect(json.contains(#""cache_control":{"ttl":"1h","type":"ephemeral"}"#))
        #expect(json.contains(#""thinking":{"type":"disabled"}"#))
    }

    @Test func theSameRequestEncodesToTheSameBytes() throws {
        let tool = ToolDefinition(name: "open_pages", description: "d", inputSchemaJSON: #"{"type":"object","properties":{"pages":{"type":"string"},"a":{"type":"string"}}}"#)
        let request = ClaudeRequest(purpose: .detailedAnswer, model: .opus, maxTokens: 600, system: [.text("s")],
                                    messages: [ClaudeMessage(role: .user, content: [.text("q")])], tools: [tool])
        #expect(try ClaudeRequestEncoder.body(for: request, stream: true) == ClaudeRequestEncoder.body(for: request, stream: true))
    }
}

struct ClaudeStreamDecoderTests {
    private func decode(_ lines: [String], model: ClaudeModel = .haiku) throws -> [AnswerEvent] {
        var decoder = ClaudeStreamDecoder(model: model)
        return try lines.flatMap { try decoder.consume(line: $0) }
    }

    @Test func textAndUsageSplitByTTLAreRead() throws {
        let events = try decode([SSE.start(input: 300, cacheRead: 50_000, write5m: 0, write1h: 2_000)] + SSE.text("Кілька місяців.") + SSE.end(output: 31))
        #expect(events.first == .text("Кілька місяців."))
        guard case .finished(let reason, let usage, let content) = events.last else {
            Issue.record("no finish")
            return
        }
        #expect(reason == "end_turn")
        #expect(usage == TokenUsage(inputTokens: 300, cacheWrite5mTokens: 0, cacheWrite1hTokens: 2_000, cacheReadTokens: 50_000, outputTokens: 31))
        #expect(content == [.text("Кілька місяців.")])
    }

    @Test func aStreamWithoutUsageIsAnErrorNotZero() {
        #expect(throws: ClaudeError.usageMissing) { try decode(SSE.text("a") + [#"data: {"type":"message_stop"}"#]) }
    }

    @Test func aDetailedAnswerThatWroteToTheCacheFails() {
        #expect(throws: ClaudeError.cacheWriteOnDetailedModel(tokens: 1)) {
            try decode([SSE.start(write5m: 1)] + SSE.text("a") + SSE.end(), model: .opus)
        }
    }

    @Test func citationsThinkingAndToolUseAreKept() throws {
        let events = try decode([
            SSE.start(),
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hm"}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"sig"}}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"citations_delta","citation":{"type":"search_result_location","cited_text":"12-бітний АЦП","source":"zmist://f1/12","title":"Note, p. 12","search_result_index":0,"start_block_index":0,"end_block_index":1}}}"#,
            #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"АЦП"}}"#,
            #"data: {"type":"content_block_start","index":2,"content_block":{"type":"tool_use","id":"tu_1","name":"open_pages","input":{}}}"#,
            #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"{\"pages\":"}}"#,
            #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"\"f1:13\"}"}}"#,
        ] + SSE.end(reason: "tool_use"), model: .opus)
        #expect(events.contains(.citation(Citation(source: "zmist://f1/12", title: "Note, p. 12", citedText: "12-бітний АЦП"))))
        guard case .finished(_, _, let content) = events.last else {
            Issue.record("no finish")
            return
        }
        #expect(content == [.thinking(text: "hm", signature: "sig"), .text("АЦП"), .toolUse(id: "tu_1", name: "open_pages", inputJSON: #"{"pages":"f1:13"}"#)])
    }

    @Test func aMidStreamOverloadIsTyped() {
        #expect(throws: ClaudeError.overloaded) {
            try decode([SSE.start(), #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#])
        }
    }
}

struct ClaudeClientTests {
    private let request = ClaudeRequest(purpose: .quickAnswer, model: .haiku, maxTokens: 120, system: [.text("s")],
                                        messages: [ClaudeMessage(role: .user, content: [.text("q")])])

    private func run(_ replies: [FakeHTTPTransport.Reply], time: ManualTimeSource = ManualTimeSource()) async -> (Result<[AnswerEvent], Error>, FakeHTTPTransport) {
        let transport = FakeHTTPTransport(replies)
        let client = ClaudeClient(vault: InMemoryKeyVault(secrets: [.claudeAPIKey: "sk-ant-key"]), transport: transport, time: time)
        let advancing = Task { while !Task.isCancelled { time.advance(by: .seconds(1)); try? await Task.sleep(nanoseconds: 1_000_000) } }
        defer { advancing.cancel() }
        do {
            var events: [AnswerEvent] = []
            for try await event in client.streamAnswer(request) { events.append(event) }
            return (.success(events), transport)
        } catch {
            return (.failure(error), transport)
        }
    }

    private func error(_ status: Int, _ type: String, details: String = "") -> FakeHTTPTransport.Reply {
        .body(status: status, Data(#"{"type":"error","error":{"type":"\#(type)","message":"m"\#(details)}}"#.utf8))
    }

    @Test(arguments: [
        (401, "authentication_error", ClaudeError.invalidKey),
        (402, "billing_error", ClaudeError.balanceEmpty),
        (400, "invalid_request_error", ClaudeError.badRequest("m")),
    ])
    func refusalsAreTypedAndNotRetried(status: Int, type: String, expected: ClaudeError) async {
        let (result, transport) = await run([error(status, type), .lines(status: 200, SSE.answer("x"))])
        #expect(throws: expected) { try result.get() }
        #expect(transport.requests.count == 1)
    }

    @Test func aSpendCapIsNotARateLimitAndIsNotRetried() async {
        let (result, transport) = await run([error(429, "rate_limit_error", details: #","details":{"error_code":"enforced_spend_limit_reached"}"#)])
        #expect(throws: ClaudeError.spendCapReached) { try result.get() }
        #expect(transport.requests.count == 1)
    }

    @Test func anOverloadIsRetriedOnceBeforeAnyText() async throws {
        let (result, transport) = await run([error(529, "overloaded_error"), .lines(status: 200, SSE.answer("Так."))])
        let events = try result.get()
        #expect(events.first == .text("Так."))
        #expect(transport.requests.count == 2)
    }

    @Test func onlyOneRetry() async {
        let (result, transport) = await run([error(529, "overloaded_error"), error(529, "overloaded_error"), .lines(status: 200, SSE.answer("x"))])
        #expect(throws: ClaudeError.overloaded) { try result.get() }
        #expect(transport.requests.count == 2)
    }

    @Test func noRetryAfterTextReachedTheUser() async {
        let broken = [SSE.start()] + SSE.text("Пів") + [#"data: {"type":"error","error":{"type":"overloaded_error","message":"x"}}"#]
        let (result, transport) = await run([.lines(status: 200, broken), .lines(status: 200, SSE.answer("x"))])
        #expect(throws: ClaudeError.overloaded) { try result.get() }
        #expect(transport.requests.count == 1)
    }

    @Test func theKeyAndVersionTravelInHeaders() async throws {
        let (_, transport) = await run([.lines(status: 200, SSE.answer("x"))])
        let sent = try #require(transport.requests.first)
        #expect(sent.value(forHTTPHeaderField: "x-api-key") == "sk-ant-key")
        #expect(sent.value(forHTTPHeaderField: "anthropic-version") == "2026-10-21")
        #expect(String(decoding: sent.httpBody ?? Data(), as: UTF8.self).contains("sk-ant-key") == false)
    }

    @Test func aMissingKeySendsNothing() async {
        let transport = FakeHTTPTransport([])
        let client = ClaudeClient(vault: InMemoryKeyVault(), transport: transport)
        await #expect(throws: ClaudeError.missingKey) { for try await _ in client.streamAnswer(request) {} }
        #expect(transport.requests.isEmpty)
    }

    @Test func countTokensReadsInputTokens() async throws {
        let transport = FakeHTTPTransport([.body(status: 200, Data(#"{"input_tokens":4321}"#.utf8))])
        let client = ClaudeClient(vault: InMemoryKeyVault(secrets: [.claudeAPIKey: "k"]), transport: transport)
        #expect(try await client.countTokens(request) == 4_321)
        let body = String(decoding: transport.requests.first?.httpBody ?? Data(), as: UTF8.self)
        #expect(!body.contains("max_tokens"))
    }
}
