import Foundation
import Observation

/// The state of one key field: what was pasted and what the check said.
public enum KeyCheckState: Equatable, Sendable {
    case notChecked
    case checking
    case finished(KeyCheckResult)

    public var works: Bool { self == .finished(.works) }
}

/// One API key field with a "Check" button (screens 1 and 17). A key that
/// works is saved to the vault; any other result saves nothing.
@MainActor
@Observable
public final class KeyEntryModel {
    public let kind: SecretKind
    public var draft: String {
        didSet { if draft != oldValue { checkState = .notChecked } }
    }
    public private(set) var checkState: KeyCheckState = .notChecked
    public private(set) var saveError: KeyVaultError?
    /// The masked form of the saved key, if there is one.
    public private(set) var savedKeyMask: String?

    private let vault: any KeyVault
    private let checker: any KeyChecker

    public init(kind: SecretKind, vault: any KeyVault, checker: any KeyChecker) {
        self.kind = kind
        self.vault = vault
        self.checker = checker
        self.draft = ""
        refreshSavedKey()
    }

    public func refreshSavedKey() {
        do {
            savedKeyMask = try vault.readSecret(kind).map(SecretFormatting.maskedKey)
            saveError = nil
        } catch let error as KeyVaultError {
            saveError = error
        } catch {
            saveError = .keychainFailed(status: -1, operation: "read")
        }
    }

    /// Checks the pasted key. A second tap while checking does nothing; a
    /// result for a draft the user has since changed is dropped.
    public func checkDraft() async {
        guard checkState != .checking else { return }
        let key: String
        do {
            key = try SecretFormatting.cleanedKey(draft)
        } catch {
            return
        }
        let checkedDraft = draft
        checkState = .checking
        let result = await checker.checkKey(key, for: kind)
        guard draft == checkedDraft else { return }
        checkState = .finished(result)
        guard result == .works else { return }
        do {
            try vault.saveSecret(key, for: kind)
            savedKeyMask = SecretFormatting.maskedKey(key)
            saveError = nil
        } catch let error as KeyVaultError {
            saveError = error
        } catch {
            saveError = .keychainFailed(status: -1, operation: "save")
        }
    }
}
