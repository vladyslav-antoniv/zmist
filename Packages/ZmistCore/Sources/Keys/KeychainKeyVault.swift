import Foundation
import Security

/// Stores secrets as generic passwords in the user's Keychain.
public struct KeychainKeyVault: KeyVault {
    private let service: String

    public init(service: String) {
        self.service = service
    }

    public func readSecret(_ kind: SecretKind) throws -> String? {
        var query = baseQuery(for: kind)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
                throw KeyVaultError.keychainFailed(status: errSecDecode, operation: "read")
            }
            return value
        case errSecItemNotFound:
            return nil
        default:
            throw KeyVaultError.keychainFailed(status: status, operation: "read")
        }
    }

    public func saveSecret(_ value: String, for kind: SecretKind) throws {
        let data = Data(value.utf8)
        let update: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(baseQuery(for: kind) as CFDictionary, update as CFDictionary)
        switch updateStatus {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = baseQuery(for: kind)
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw KeyVaultError.keychainFailed(status: addStatus, operation: "add")
            }
        default:
            throw KeyVaultError.keychainFailed(status: updateStatus, operation: "update")
        }
    }

    public func deleteSecret(_ kind: SecretKind) throws {
        let status = SecItemDelete(baseQuery(for: kind) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeyVaultError.keychainFailed(status: status, operation: "delete")
        }
    }

    private func baseQuery(for kind: SecretKind) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue,
        ]
    }
}
