# Stage 7 contract — work tools

Jira, Confluence and Figma through Anthropic's MCP connector, read-only,
switched on per space. Nothing is called today: every test uses fakes.

```
 Space.workTools ──on──▶ WorkToolsSource.servers(for:) ── tokens from the Keychain
                                 │                         (a service without a token is left out)
                                 ▼
 detailed answer only ── ClaudeRequest.mcpServers ──▶ encoder: "mcp_servers" + one "mcp_toolset"
                                                      per server, default off, read tools on
                                                      header anthropic-beta: mcp-client-2025-11-20
 quick answer, page selection ── never (RequestGuard refuses)
```

## Types

- `WorkTool` (`atlassian` = Jira + Confluence, `figma`): server name, URL,
  read tools, Keychain kind.
- `MCPServer { name, url, token, readTools }`
- `protocol WorkToolsSource { func servers(for space: Space) throws -> [MCPServer] }`;
  `KeychainWorkTools(vault:)`; tests use a fake.
- `KeyKind.atlassianToken`, `KeyKind.figmaToken`.
- `ClaudeRequestRefusal.workToolsOutsideDetailedAnswer`.

## Tests

| Test | Bug it catches |
|------|----------------|
| a space with work tools off sends no `mcp_servers` | the user's tickets reached by a space that never opted in |
| a space with them on sends each connected server with its token, every tool off by default and only read tools on, with the beta header | a write tool callable; a request the API rejects |
| no allowed tool name looks like a write (`create`, `edit`, `update`, `delete`, `add`, `transition`, `use_figma`, `upload`, `send`) | someone adding a write tool to the allowlist |
| a service without a token is left out, not sent with an empty token | a request that fails for every question |
| quick and selection requests never carry MCP; the guard refuses it | the shared Haiku prefix broken; seconds added to the quick answer |
| a detailed request with work tools still has no `cache_control` | the no-cache guardrail broken by the toolset |
| a stream with `mcp_tool_use` / `mcp_tool_result` blocks still gives the text and `usage` | an answer lost when a tool was used |
