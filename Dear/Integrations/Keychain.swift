import Foundation
import Security

/// Integration tokens live in the Keychain, never in the notes folder or the integrations file.
enum Keychain {
    private static let service = "com.levensailor.dear.integration"

    private static func base(_ account: String, dataProtection: Bool) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        #if os(macOS)
        // The data-protection keychain needs a signed app; unsigned dev builds fall back to the login keychain.
        if dataProtection { q[kSecUseDataProtectionKeychain as String] = true }
        #endif
        return q
    }

    static func set(_ value: String, for account: String) {
        for dp in [true, false] {
            SecItemDelete(base(account, dataProtection: dp) as CFDictionary)
            var q = base(account, dataProtection: dp)
            q[kSecValueData as String] = Data(value.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            if SecItemAdd(q as CFDictionary, nil) == errSecSuccess { return }
        }
    }

    static func get(_ account: String) -> String? {
        for dp in [true, false] {
            var q = base(account, dataProtection: dp)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data { return String(data: d, encoding: .utf8) }
        }
        return nil
    }

    static func delete(_ account: String) {
        for dp in [true, false] { SecItemDelete(base(account, dataProtection: dp) as CFDictionary) }
    }
}
