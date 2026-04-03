import Foundation
import Security

/// Manages secure storage of OAuth tokens and sensitive data in iOS Keychain.
/// All data is stored with kSecAttrAccessibleWhenUnlockedThisDeviceOnly —
/// never migrates to iCloud or other devices.
final class KeychainManager {

    static let shared = KeychainManager()
    private init() {}

    private let service = Bundle.main.bundleIdentifier ?? "com.expensetracker.app"

    enum Key: String, CaseIterable {
        case accessToken  = "gmail_access_token"
        case refreshToken = "gmail_refresh_token"
        case tokenExpiry  = "gmail_token_expiry"   // ISO-8601 date string
        case userEmail    = "gmail_user_email"
    }

    // MARK: - Write

    func save(_ value: String, for key: Key) throws {
        guard let data = value.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }

        // Always delete first to handle updates cleanly
        let deleteQuery = baseQuery(for: key)
        SecItemDelete(deleteQuery as CFDictionary)

        var addQuery = baseQuery(for: key)
        addQuery[kSecValueData as String] = data

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
    }

    // MARK: - Read

    func load(for key: Key) throws -> String {
        var query = baseQuery(for: key)
        query[kSecReturnData as String]  = kCFBooleanTrue
        query[kSecMatchLimit as String]  = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            throw KeychainError.itemNotFound
        }
        return value
    }

    func loadOptional(for key: Key) -> String? {
        try? load(for: key)
    }

    // MARK: - Delete

    func delete(for key: Key) {
        SecItemDelete(baseQuery(for: key) as CFDictionary)
    }

    func deleteAll() {
        Key.allCases.forEach { delete(for: $0) }
    }

    // MARK: - Private

    private func baseQuery(for key: Key) -> [String: Any] {
        [
            kSecClass as String       : kSecClassGenericPassword,
            kSecAttrService as String : service,
            kSecAttrAccount as String : key.rawValue,
            // Device-only: survives backup lock; never synced to iCloud
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
    }
}

// MARK: - Errors

enum KeychainError: LocalizedError {
    case encodingFailed
    case saveFailed(OSStatus)
    case itemNotFound

    var errorDescription: String? {
        switch self {
        case .encodingFailed:          return "Failed to encode value for Keychain."
        case .saveFailed(let status):  return "Keychain write error: OSStatus \(status)."
        case .itemNotFound:            return "Keychain item not found."
        }
    }
}
