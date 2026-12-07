import Foundation

/// The secrets Zmist keeps. Each one lives only in the Keychain.
public enum SecretKind: String, Sendable, CaseIterable {
    case claudeAPIKey = "claude-api-key"
    case sonioxAPIKey = "soniox-api-key"
    /// Work tools (1.0 spec §5.2): OAuth access tokens for the MCP servers.
    case atlassianToken = "atlassian-token"
    case figmaToken = "figma-token"
}

public enum KeyVaultError: Error, Equatable, Sendable {
    /// The Keychain refused. `status` is the `OSStatus` it returned.
    case keychainFailed(status: Int32, operation: String)
    case emptyKey
}

/// Where API keys are stored. The app uses the Keychain; tests use memory.
public protocol KeyVault: Sendable {
    /// `nil` means no key was ever saved. A Keychain failure throws.
    func readSecret(_ kind: SecretKind) throws -> String?
    func saveSecret(_ value: String, for kind: SecretKind) throws
    func deleteSecret(_ kind: SecretKind) throws
}

public enum SecretFormatting {
    /// What a pasted key looks like on screen: the prefix and the last four
    /// characters, never the middle. `sk-ant-api03-…3f9a` → `sk-ant-••••3f9a`.
    public static func maskedKey(_ key: String) -> String {
        let visibleTail = 4
        let knownPrefix = "sk-ant-"
        guard key.count > visibleTail * 2 else { return String(repeating: "•", count: key.count) }
        let prefix = key.hasPrefix(knownPrefix) ? knownPrefix : ""
        return prefix + String(repeating: "•", count: 16) + key.suffix(visibleTail)
    }

    /// Removes whitespace and line breaks that come along with a paste.
    public static func cleanedKey(_ pasted: String) throws -> String {
        let cleaned = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw KeyVaultError.emptyKey }
        return cleaned
    }
}
