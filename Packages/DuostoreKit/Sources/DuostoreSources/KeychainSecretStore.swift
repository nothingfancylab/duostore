import Foundation
import Security

/// Generic-password Keychain storage. Not exercised by any test.
///
/// An item written to the data-protection keychain is invisible to the file-based one, so:
/// - `delete` removes both variants and tolerates success, not-found and missing-entitlement from each;
/// - `read` tries data-protection first, then the file-based keychain on not-found or missing-entitlement;
/// - `save` deletes both variants, then adds to data-protection, falling back to file-based on missing-entitlement.
///
/// Delete-then-add is not atomic: a failure between the two leaves no stored value.
public struct KeychainSecretStore: SecretStore {
    public struct Failure: Error, Equatable, Sendable {
        public let status: OSStatus
    }

    private let service: String

    public init(service: String) {
        self.service = service
    }

    private func query(_ account: String, dataProtection: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
        if dataProtection {
            query[kSecUseDataProtectionKeychain as String] = true
        }
        return query
    }

    public func save(_ data: Data, account: String) throws {
        try delete(account: account)
        var status = SecItemAdd(addQuery(account, data, dataProtection: true) as CFDictionary, nil)
        if status == errSecMissingEntitlement {
            status = SecItemAdd(addQuery(account, data, dataProtection: false) as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    public func read(account: String) throws -> Data? {
        for dataProtection in [true, false] {
            var item = query(account, dataProtection: dataProtection)
            item[kSecReturnData as String] = true
            item[kSecMatchLimit as String] = kSecMatchLimitOne
            var found: CFTypeRef?
            let status = SecItemCopyMatching(item as CFDictionary, &found)
            if status == errSecSuccess {
                guard let data = found as? Data else { throw Failure(status: errSecDecode) }
                return data
            }
            guard status == errSecItemNotFound || status == errSecMissingEntitlement else {
                throw Failure(status: status)
            }
        }
        return nil
    }

    public func delete(account: String) throws {
        for dataProtection in [true, false] {
            let status = SecItemDelete(query(account, dataProtection: dataProtection) as CFDictionary)
            let tolerated = [errSecSuccess, errSecItemNotFound, errSecMissingEntitlement]
            guard tolerated.contains(status) else { throw Failure(status: status) }
        }
    }

    private func addQuery(_ account: String, _ data: Data, dataProtection: Bool) -> [String: Any] {
        var item = query(account, dataProtection: dataProtection)
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return item
    }
}
