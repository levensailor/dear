import Foundation
import Security

/// The Keychain copy of an integration token stays on this device: never in the notes folder, the integrations
/// file, or iCloud Keychain. GitHub and GitLab tokens are also copied to a private iCloud record by HostTokenSync.
enum Keychain {
    private static let service = "com.levensailor.dear.integration"

    /// macOS tries the data-protection keychain first; unsigned dev builds can't use it and fall back to the login
    /// keychain (which never syncs). iOS has only the one keychain.
    private static var keychains: [Bool] {
        #if os(macOS)
        [true, false]
        #else
        [true]
        #endif
    }

    private static func base(_ account: String, dataProtection: Bool) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        #if os(macOS)
        if dataProtection { q[kSecUseDataProtectionKeychain as String] = true }
        #endif
        if dataProtection { q[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny }
        return q
    }

    /// Attributes that keep an item on this device.
    private static func localOnly(dataProtection: Bool) -> [String: Any] {
        guard dataProtection else { return [:] }
        return [kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                kSecAttrSynchronizable as String: kCFBooleanFalse as Any]
    }

    static func set(_ value: String, for account: String) {
        let data = Data(value.utf8)
        for dp in keychains {
            let match = base(account, dataProtection: dp)
            var attrs = localOnly(dataProtection: dp)
            attrs[kSecValueData as String] = data
            switch SecItemUpdate(match as CFDictionary, attrs as CFDictionary) {
            case errSecSuccess:
                return
            case errSecItemNotFound:
                break
            default:
                // An item that can't be changed in place (say, a synced one): replace it.
                SecItemDelete(match as CFDictionary)
            }
            var add = match
            add[kSecAttrSynchronizable as String] = nil
            add.merge(attrs) { _, new in new }
            if SecItemAdd(add as CFDictionary, nil) == errSecSuccess { return }
        }
    }

    static func get(_ account: String) -> String? {
        for dp in keychains {
            var q = base(account, dataProtection: dp)
            q[kSecReturnData as String] = true
            q[kSecReturnAttributes as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
                  let item = out as? [String: Any],
                  let d = item[kSecValueData as String] as? Data,
                  let value = String(data: d, encoding: .utf8) else { continue }
            // Saved by an older version (accessible after a restore elsewhere, or synced): keep it on this device.
            if dp && !isLocalOnly(item) { set(value, for: account) }
            return value
        }
        return nil
    }

    static func delete(_ account: String) {
        for dp in keychains { SecItemDelete(base(account, dataProtection: dp) as CFDictionary) }
    }

    private static func isLocalOnly(_ item: [String: Any]) -> Bool {
        let accessible = item[kSecAttrAccessible as String] as? String
        let synced = (item[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue ?? false
        return accessible == (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String) && !synced
    }
}
