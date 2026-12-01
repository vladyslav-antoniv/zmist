import Foundation
import Testing
@testable import ZmistCore

struct KeyVaultTests {
    @Test func maskedClaudeKeyShowsOnlyThePrefixAndTheLastFour() {
        let key = "sk-ant-api03-SECRETMIDDLEPART-3f9a"
        let masked = SecretFormatting.maskedKey(key)
        #expect(masked.hasPrefix("sk-ant-"))
        #expect(masked.hasSuffix("3f9a"))
        #expect(!masked.contains("SECRET"))
        #expect(!masked.contains("api03"))
    }

    @Test func aShortKeyIsMaskedCompletely() {
        #expect(SecretFormatting.maskedKey("abcd1234") == "••••••••")
    }

    @Test func pastedKeyLosesSurroundingWhitespace() throws {
        #expect(try SecretFormatting.cleanedKey("  sk-ant-x \n") == "sk-ant-x")
    }

    @Test func aBlankPasteIsAnErrorNotAnEmptyKey() {
        #expect(throws: KeyVaultError.emptyKey) { try SecretFormatting.cleanedKey(" \n ") }
    }

    @Test func deletedSecretReadsAsAbsent() throws {
        let vault = InMemoryKeyVault(secrets: [.claudeAPIKey: "a"])
        try vault.deleteSecret(.claudeAPIKey)
        #expect(try vault.readSecret(.claudeAPIKey) == nil)
    }

    /// Touches the login Keychain, so it runs only when asked:
    /// `ZMIST_KEYCHAIN_TESTS=1 swift test --filter keychain`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZMIST_KEYCHAIN_TESTS"] == "1"))
    func keychainRoundTripOverwritesAndDeletes() throws {
        let vault = KeychainKeyVault(service: "zmist.tests.\(UUID().uuidString)")
        defer { try? vault.deleteSecret(.sonioxAPIKey) }
        try vault.saveSecret("first", for: .sonioxAPIKey)
        try vault.saveSecret("second", for: .sonioxAPIKey)
        #expect(try vault.readSecret(.sonioxAPIKey) == "second")
        try vault.deleteSecret(.sonioxAPIKey)
        #expect(try vault.readSecret(.sonioxAPIKey) == nil)
    }
}
