# Work tools: Anthropic's MCP connector, detailed answers only

1.0 spec §1.1 and the plan (`docs/design/plan-uk.html`, «Робочі сервіси»:
"MCP connector у Claude API … один механізм на всі сервіси, лише читання")
name the MCP connector. Facts from Anthropic's page
`https://platform.claude.com/docs/en/agents-and-tools/mcp-connector`, read
2026-12-01:

- A request carries `mcp_servers: [{type: "url", url, name,
  authorization_token}]` and, in `tools`, one `mcp_toolset` per server; beta
  header `mcp-client-2025-11-20`.
- An allowlist is `default_config: {enabled: false}` plus the allowed tools
  in `configs`.
- "API consumers are expected to handle the OAuth flow and obtain the access
  token prior to making the API call, and to refresh the token as needed."
- Only remote servers over Streamable HTTP or SSE; only tool calls of MCP.
- Not eligible for zero data retention.

Server URLs, from the Atlassian and Figma plugin configs on this Mac
(2026-12-01): `https://mcp.atlassian.com/v2/mcp` (Jira and Confluence, one
server) and `https://mcp.figma.com/mcp`. The read tool names are those
servers' tool lists as seen the same day. **Both are assumptions until a
real call** — server names and tools change.

## Choices

| Choice | Chosen | Why | Alternative |
|--------|--------|-----|-------------|
| Mechanism | MCP connector in the request | No server, no MCP client in the app; matches the plan | A local MCP client: a new dependency and a second tool loop |
| Which answers | Detailed only | Quick and selection share a byte-identical prefix and target ~1 s; a tool call takes seconds | Quick too: breaks the prefix guardrail |
| Read-only | Allowlist of read tools, everything else off | A new write tool on the server stays off by default | Denylist: a new write tool would be on |
| Switch | The space's existing `work_tools` | One switch per space, as screen 4 shows | One switch per service: more UI, no use case named |
| Tokens | Keychain, global (`atlassian-token`, `figma-token`) | A token belongs to the account, not the space; spec §5.2 | Per space: the same token pasted many times |
| No token | The service is left out | A request with an empty token would fail every time | Fail the answer: punishes a space that only uses one service |

## What it changes in the spec

- §4.3 «At most one tool round» is about Zmist's own tools (`open_pages`,
  `search`). MCP calls run on Anthropic's side inside the one request; Zmist
  cannot cap their number. Each tool result is billed as input. The cost of
  a detailed answer with work tools is not in §7.2's estimate.
- §5.3 «What leaves the Mac»: the tokens go to Anthropic inside each
  detailed request of a space that has work tools on; Anthropic calls
  Atlassian and Figma.

## What needs you

- **Getting the tokens.** The OAuth flow is not built. For a first test,
  Anthropic's page shows the MCP Inspector (`npx @modelcontextprotocol/inspector`
  → «Quick OAuth Flow») giving an access token to paste into Settings.
  Tokens expire; refresh is not built.
- **Figma's server** expects a header (`X-Figma-Plugin-Bundle` in its plugin
  config) that the connector cannot send. Whether it works without it is
  unknown.
- The roadmap check — "a question about a ticket returns its status with a
  link" — needs a real token and a real ticket.
