import Testing
import Foundation
@testable import Hydrophone

/// Request URLs carry the login (Subsonic's design), so they must never be
/// written to disk. See docs/02-opensubsonic-api.md.
struct CredentialLeakTests {
    @Test func serverSessionsHaveNoURLCache() {
        #expect(URLSession.uncached.configuration.urlCache == nil)
    }

    @Test func legacyCacheIsRemovedAndArtworkKept() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for name in ["Cache.db", "Cache.db-wal", "Artwork"] {
            try Data("x".utf8).write(to: directory.appendingPathComponent(name))
        }
        URLCache.removeLegacyStore(in: directory)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["Artwork"])
    }

    @Test func keychainErrorsReadAsSentences() {
        let error: any Error = KeychainError(status: errSecAuthFailed)
        #expect(!error.localizedDescription.contains("KeychainError"))
    }
}

struct AccountIdentityTests {
    private func login(_ user: String, _ secret: String,
                       _ method: ServerCredentials.AuthMethod) -> ServerCredentials {
        ServerCredentials(baseURL: URL(string: "https://music.example")!, username: user,
                          secret: secret, authMethod: method)
    }

    @Test func passwordChangeKeepsTheAccountButAPIKeyChangeDoesNot() {
        #expect(login("a", "old", .tokenSalt).isSameAccount(as: login("a", "new", .tokenSalt)))
        #expect(!login("a", "x", .tokenSalt).isSameAccount(as: login("b", "x", .tokenSalt)))
        #expect(!login("", "key1", .apiKey).isSameAccount(as: login("", "key2", .apiKey)))
    }
}
