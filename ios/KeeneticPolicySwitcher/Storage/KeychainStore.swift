import Foundation
import Security

/// Stores the router's admin password in the Keychain — never in
/// UserDefaults, Info.plist, or code (docs/keenetic-policy-switcher-ios-tz.md §6.3).
enum KeychainStore {
    private static let service = "com.keeneticpolicyswitcher.router-password"

    /// Adds first and falls back to updating on a duplicate-item error,
    /// rather than checking for an existing item and then adding/updating
    /// based on that — a check-then-act race that could lose a concurrent
    /// write (and inconsistently signal success) is unnecessary when
    /// `SecItemAdd` already reports the duplicate atomically.
    static func savePassword(_ password: String, account: String) throws {
        let data = Data(password.utf8)
        var query = baseQuery(account: account)
        query[kSecValueData as String] = data

        let addStatus = SecItemAdd(query as CFDictionary, nil)
        if addStatus == errSecSuccess { return }
        guard addStatus == errSecDuplicateItem else { throw KeychainError.unhandled(addStatus) }

        let update: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(baseQuery(account: account) as CFDictionary, update as CFDictionary)
        guard updateStatus == errSecSuccess else { throw KeychainError.unhandled(updateStatus) }
    }

    static func readPassword(account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func deletePassword(account: String) {
        let query = baseQuery(account: account)
        SecItemDelete(query as CFDictionary)
    }

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

enum KeychainError: Error, LocalizedError {
    case unhandled(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unhandled(let status):
            return "Keychain error (\(status))."
        }
    }
}
