import Foundation

/// A `KeyVault` that forgets everything on quit. For tests and previews.
public final class InMemoryKeyVault: KeyVault, @unchecked Sendable {
    private let lock = NSLock()
    private var secrets: [SecretKind: String]

    public init(secrets: [SecretKind: String] = [:]) {
        self.secrets = secrets
    }

    public func readSecret(_ kind: SecretKind) throws -> String? {
        lock.withLock { secrets[kind] }
    }

    public func saveSecret(_ value: String, for kind: SecretKind) throws {
        lock.withLock { secrets[kind] = value }
    }

    public func deleteSecret(_ kind: SecretKind) throws {
        _ = lock.withLock { secrets.removeValue(forKey: kind) }
    }
}
