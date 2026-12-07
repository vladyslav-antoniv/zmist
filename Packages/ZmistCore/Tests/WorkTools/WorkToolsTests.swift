import Foundation
import GRDB
import Testing
@testable import ZmistCore

struct FixedWorkTools: WorkToolsSource {
    let list: [MCPServer]
    func servers(for space: Space) throws -> [MCPServer] { space.workTools ? list : [] }
}

struct WorkToolsTests {
    private let atlassian = MCPServer(name: "atlassian", url: URL(string: "https://mcp.atlassian.com/v2/mcp")!,
                                      token: "atl-token", readTools: WorkTool.atlassian.readTools)

    private func json(_ request: ClaudeRequest) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: ClaudeRequestEncoder.body(for: request, stream: true)) as? [String: Any])
    }

    private func detailed(_ servers: [MCPServer]) -> ClaudeRequest {
        DetailedPromptLayout.request(model: .sonnet, context: AnswerContext(space: Space(name: "Робота", icon: .briefcase, workTools: true)),
                                     window: ConversationWindow(summary: "", utterances: []), callStart: Date(),
                                     question: "Який статус ZM-12?", workTools: servers)
    }

    @Test func aSpaceWithWorkToolsOffSendsNoServers() throws {
        let vault = InMemoryKeyVault(secrets: [.atlassianToken: "atl", .figmaToken: "fig"])
        #expect(try KeychainWorkTools(vault: vault).servers(for: Space(name: "Навчання", icon: .book)).isEmpty)
    }

    @Test func aServiceWithoutATokenIsLeftOut() throws {
        let vault = InMemoryKeyVault(secrets: [.atlassianToken: "atl"])
        let servers = try KeychainWorkTools(vault: vault).servers(for: Space(name: "Робота", icon: .briefcase, workTools: true))
        #expect(servers.map(\.name) == ["atlassian"])
        #expect(servers.first?.token == "atl")
    }

    @Test func theRequestCarriesEachServerWithEveryToolOffButTheReadTools() throws {
        let body = try json(detailed([atlassian]))
        let servers = try #require(body["mcp_servers"] as? [[String: Any]])
        #expect(servers.count == 1)
        #expect(servers.first?["type"] as? String == "url")
        #expect(servers.first?["url"] as? String == "https://mcp.atlassian.com/v2/mcp")
        #expect(servers.first?["authorization_token"] as? String == "atl-token")
        let toolset = try #require((body["tools"] as? [[String: Any]])?.first { $0["type"] as? String == "mcp_toolset" })
        #expect(toolset["mcp_server_name"] as? String == "atlassian")
        #expect((toolset["default_config"] as? [String: Bool])?["enabled"] == false)
        let configs = try #require(toolset["configs"] as? [String: [String: Bool]])
        #expect(Set(configs.keys) == Set(WorkTool.atlassian.readTools))
        #expect(configs.values.allSatisfy { $0["enabled"] == true })
    }

    @Test func noAllowedToolLooksLikeAWrite() {
        let writeWords = ["create", "edit", "update", "delete", "add", "transition", "use_figma", "upload", "send", "generate", "move", "assign"]
        for tool in WorkTool.allCases.flatMap(\.readTools) {
            #expect(!writeWords.contains { tool.lowercased().contains($0) }, "\(tool) looks like a write")
        }
    }

    @Test func aDetailedRequestWithWorkToolsStillHasNoCacheControl() throws {
        let request = detailed([atlassian])
        let text = String(decoding: try ClaudeRequestEncoder.body(for: request, stream: true), as: UTF8.self)
        #expect(!text.contains("cache_control"))
        try RequestGuard.check(request)
    }

    @Test func theGuardRefusesWorkToolsOnAnythingButADetailedAnswer() {
        let quick = ClaudeRequest(purpose: .quickAnswer, model: .haiku, maxTokens: 120, system: [.text("s")],
                                  messages: [ClaudeMessage(role: .user, content: [.text("q")])], mcpServers: [atlassian])
        #expect(throws: ClaudeRequestRefusal.workToolsOutsideDetailedAnswer) { try RequestGuard.check(quick) }
    }

    @Test func theBetaHeaderTravelsOnlyWithWorkTools() async throws {
        for (servers, header) in [([atlassian], Optional("mcp-client-2025-11-20")), ([], nil)] {
            let transport = FakeHTTPTransport([.lines(status: 200, SSE.answer("x"))])
            let client = ClaudeClient(vault: InMemoryKeyVault(secrets: [.claudeAPIKey: "sk-ant-key"]), transport: transport)
            for try await _ in client.streamAnswer(detailed(servers)) {}
            #expect(transport.requests.first?.value(forHTTPHeaderField: "anthropic-beta") == header)
        }
    }

    @Test func aStreamWithMCPBlocksStillGivesTheTextAndUsage() throws {
        var decoder = ClaudeStreamDecoder(model: .sonnet)
        let lines = [SSE.start(input: 4_000)] + [
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"mcp_tool_use","id":"mcptoolu_1","name":"getJiraIssue","server_name":"atlassian","input":{}}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":"{\"issueIdOrKey\":\"ZM-12\"}"}}"#,
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"mcp_tool_result","tool_use_id":"mcptoolu_1","is_error":false,"content":[{"type":"text","text":"ZM-12: In review"}]}}"#,
            #"data: {"type":"content_block_stop","index":1}"#,
        ] + SSE.text("ZM-12 на рев'ю.", index: 2) + SSE.end(output: 20)
        let events = try lines.flatMap { try decoder.consume(line: $0) }
        #expect(events.contains(.text("ZM-12 на рев'ю.")))
        guard case .finished(_, let usage, _) = events.last else {
            Issue.record("the stream should finish")
            return
        }
        #expect(usage.inputTokens == 4_000)
        #expect(usage.outputTokens == 20)
    }
}

@MainActor
struct WorkToolsAnswerTests {
    @Test func onlyTheDetailedAnswerCarriesWorkTools() async throws {
        let database = try AppDatabase.inMemory()
        let space = try await DatabaseSpaceStore(database: database).insertSpace(Space(name: "Робота", icon: .briefcase, workTools: true))
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let conversation = try await database.writer.write { db -> Conversation in
            var conversation = Conversation(spaceId: space.id!, topic: "", startedAt: start)
            try conversation.insert(db)
            var line = StoredMessage(conversationId: conversation.id!, kind: .utterance, speaker: .them, text: "Який статус ZM-12?",
                                     startedAt: start, endedAt: start.addingTimeInterval(2))
            try line.insert(db)
            return conversation
        }
        let usage = TokenUsage(inputTokens: 100, outputTokens: 10)
        let provider = FakeAnswerProvider([.answer("Коротко.", usage), .answer("Докладно.", usage)])
        let server = MCPServer(name: "atlassian", url: URL(string: "https://mcp.atlassian.com/v2/mcp")!, token: "t", readTools: ["getJiraIssue"])
        let coordinator = AnswerCoordinator(conversation: conversation, dependencies: AnswerDependencies(
            provider: provider, conversations: DatabaseConversationStore(database: database), usage: DatabaseUsageRecorder(database: database),
            ledger: DatabaseCostLedger(database: database), settings: InMemorySettingsStore(), context: { AnswerContext(space: space) },
            workTools: FixedWorkTools(list: [server]), now: { start.addingTimeInterval(60) }
        ))
        await coordinator.handle(KeyPress(kind: .quick, origin: .hotkey))
        await waitUntilOnMain { coordinator.cards.first?.state == .finished }
        await coordinator.handle(KeyPress(kind: .detailed, origin: .hotkey))
        await waitUntilOnMain { coordinator.cards.count == 2 && coordinator.cards[1].state == .finished }
        #expect(provider.requests.map(\.purpose) == [.quickAnswer, .detailedAnswer])
        #expect(provider.requests.map(\.mcpServers.count) == [0, 1])
    }
}
