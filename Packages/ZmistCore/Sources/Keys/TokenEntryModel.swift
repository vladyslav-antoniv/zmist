import Foundation
import Observation

/// A work-tool token field (screen 17): paste and save, or remove. Zmist does
/// not call Atlassian or Figma, so there is nothing to check (1.0 spec §5.3).
@MainActor
@Observable
public final class TokenEntryModel {
    public let kind: SecretKind
    public var draft = ""
    public private(set) var savedMask: String?
    public private(set) var problem: KeyVaultError?

    private let vault: any KeyVault

    public init(kind: SecretKind, vault: any KeyVault) {
        self.kind = kind
        self.vault = vault
        refresh()
    }

    public func save() {
        guard let token = try? SecretFormatting.cleanedKey(draft) else { return }
        perform("save") {
            try vault.saveSecret(token, for: kind)
            draft = ""
        }
    }

    public func remove() {
        perform("delete") { try vault.deleteSecret(kind) }
    }

    private func refresh() {
        perform("read") { savedMask = try vault.readSecret(kind).map(SecretFormatting.maskedKey) }
    }

    private func perform(_ operation: String, _ change: () throws -> Void) {
        do {
            try change()
            if operation != "read" { savedMask = try vault.readSecret(kind).map(SecretFormatting.maskedKey) }
            problem = nil
        } catch let error as KeyVaultError {
            problem = error
        } catch {
            problem = .keychainFailed(status: -1, operation: operation)
        }
    }
}
