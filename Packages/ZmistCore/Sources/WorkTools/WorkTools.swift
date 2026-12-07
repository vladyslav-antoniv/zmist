import Foundation

/// One remote MCP server a detailed answer may read (1.0 spec §1.1).
public struct MCPServer: Sendable, Equatable {
    public let name: String
    public let url: URL
    public let token: String
    /// Every other tool of the server stays off.
    public let readTools: [String]
}

/// The services Zmist can read, read-only, through Anthropic's MCP connector
/// (docs/decisions/2026-12-01-work-tools.md).
public enum WorkTool: String, Sendable, CaseIterable {
    /// Jira and Confluence: one Atlassian server.
    case atlassian
    case figma

    var serverURL: URL {
        switch self {
        case .atlassian: URL(string: "https://mcp.atlassian.com/v2/mcp")!
        case .figma: URL(string: "https://mcp.figma.com/mcp")!
        }
    }

    public var keyKind: SecretKind {
        switch self {
        case .atlassian: .atlassianToken
        case .figma: .figmaToken
        }
    }

    /// The servers' read tools as listed on 2026-12-01.
    var readTools: [String] {
        switch self {
        case .atlassian:
            ["atlassianUserInfo", "getAccessibleAtlassianResources", "getJiraIssue", "searchJiraIssuesUsingJql",
             "listJiraIssueComments", "getConfluenceContent", "searchConfluence", "search"]
        case .figma:
            ["whoami", "get_metadata", "get_design_context", "get_screenshot", "get_variable_defs", "get_figjam",
             "get_comments", "get_libraries", "search_design_system"]
        }
    }
}

/// The servers a space's detailed answers may read.
public protocol WorkToolsSource: Sendable {
    func servers(for space: Space) throws -> [MCPServer]
}

/// Tokens from the Keychain; a service without one is left out.
public struct KeychainWorkTools: WorkToolsSource {
    private let vault: any KeyVault

    public init(vault: any KeyVault) {
        self.vault = vault
    }

    public func servers(for space: Space) throws -> [MCPServer] {
        guard space.workTools else { return [] }
        return try WorkTool.allCases.compactMap { tool in
            guard let token = try vault.readSecret(tool.keyKind), !token.isEmpty else { return nil }
            return MCPServer(name: tool.rawValue, url: tool.serverURL, token: token, readTools: tool.readTools)
        }
    }
}
