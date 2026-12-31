import Foundation
import Security
import os

/// The persisted server connection + authentication material.
struct ServerCredentials: Sendable, Equatable, Codable {
    var baseURL: URL
    var username: String
    /// The authentication secret. For token+salt auth this is the password;
    /// for API-key auth it is the API key.
    var secret: String
    var authMethod: AuthMethod

    enum AuthMethod: String, Sendable, CaseIterable, Codable {
        case tokenSalt
        case apiKey
    }

    /// Whether both sign in to the same library. A changed password doesn't
    /// matter; an API key does, since it is what identifies the user.
    func isSameAccount(as other: ServerCredentials) -> Bool {
        baseURL == other.baseURL && username == other.username && authMethod == other.authMethod
            && (authMethod == .tokenSalt || secret == other.secret)
    }
}

/// Abstraction over credential persistence so the client and tests can be
/// decoupled from the Keychain.
protocol CredentialStore: Sendable {
    func load() -> ServerCredentials?
    func save(_ credentials: ServerCredentials) throws
    func clear() throws
}

/// Keychain-backed credential storage. Stores the server URL, username,
/// auth method, and secret as a single generic-password item keyed by the
/// app's service identifier. The raw secret never leaves the Keychain except
/// when building authenticated requests; the derived token is never persisted.
final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    /// Finds the one item there is.
    private let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.hydrophone.credentials",
        kSecAttrAccount as String: "primary-server"
    ]
    /// Every request and several views ask for the credentials; one Keychain
    /// round-trip (an IPC to securityd) is enough. Outer nil = not read yet.
    private let cached = OSAllocatedUnfairLock<ServerCredentials??>(initialState: nil)

    func load() -> ServerCredentials? {
        cached.withLock { cached in
            if let known = cached { return known }
            // Only hits are remembered: a miss may be a denied or locked
            // Keychain rather than an absent item.
            let stored = read()
            if stored != nil { cached = .some(stored) }
            return stored
        }
    }

    private func read() -> ServerCredentials? {
        var query = item
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data
        else { return nil }
        return try? JSONDecoder().decode(ServerCredentials.self, from: data)
    }

    func save(_ credentials: ServerCredentials) throws {
        let data = try JSONEncoder().encode(credentials)
        cached.withLock { $0 = nil }

        var status = SecItemUpdate(item as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var insert = item
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            status = SecItemAdd(insert as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    func clear() throws {
        cached.withLock { $0 = nil }
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }
}

struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? {
        SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)"
    }
}

/// In-memory credential store for tests and previews.
final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: ServerCredentials?

    init(_ initial: ServerCredentials? = nil) { stored = initial }

    func load() -> ServerCredentials? { lock.withLock { stored } }
    func save(_ credentials: ServerCredentials) throws { lock.withLock { stored = credentials } }
    func clear() throws { lock.withLock { stored = nil } }
}
