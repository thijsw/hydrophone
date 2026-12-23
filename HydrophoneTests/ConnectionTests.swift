import Testing
import Foundation
@testable import Hydrophone

/// Server-address normalization.
@MainActor
struct ConnectionTests {
    private func norm(_ address: String) -> String? {
        ConnectionModel.normalizedBaseURL(from: address)?.absoluteString
    }

    @Test func keepsPlainHTTPSBase() {
        #expect(norm("https://navidrome.example.com") == "https://navidrome.example.com")
    }

    @Test func dropsTrailingSlash() {
        #expect(norm("https://navidrome.example.com/") == "https://navidrome.example.com")
    }

    @Test func stripsAppSuffixFromBrowserURL() {
        #expect(norm("https://navidrome.example.com/app") == "https://navidrome.example.com")
        #expect(norm("https://navidrome.example.com/app/") == "https://navidrome.example.com")
    }

    @Test func dropsQueryAndFragment() {
        #expect(norm("https://navidrome.example.com/app/#/album/123") == "https://navidrome.example.com")
    }

    @Test func assumesHTTPSWhenSchemeMissing() {
        #expect(norm("navidrome.example.com") == "https://navidrome.example.com")
    }

    @Test func preservesLegitimateSubpath() {
        #expect(norm("https://example.com/navidrome") == "https://example.com/navidrome")
    }

    @Test func rejectsEmpty() {
        #expect(norm("   ") == nil)
    }

    @Test func atsBlockGetsActionableTransportMessage() {
        let err = SubsonicError.transport(
            from: URLError(.appTransportSecurityRequiresSecureConnection))
        #expect(err.userMessage.contains("https://"))
        #expect(err.userMessage.contains("nas.local"))
    }

    @Test func otherURLErrorsKeepTheirDescription() {
        let err = SubsonicError.transport(from: URLError(.timedOut))
        if case let .transport(message) = err {
            #expect(message == URLError(.timedOut).localizedDescription)
        } else {
            Issue.record("expected .transport")
        }
    }

    // MARK: - Signing in

    /// Nothing listens on this port, so every attempt fails at once.
    private let saved = ServerCredentials(baseURL: URL(string: "http://127.0.0.1:1")!, username: "me",
                                          secret: "pass", authMethod: .tokenSalt)

    private func model(_ store: InMemoryCredentialStore) -> ConnectionModel {
        ConnectionModel(client: SubsonicClient(credentials: store), credentials: store)
    }

    @Test func asksToSignInOnlyWithoutAnAccount() {
        #expect(model(InMemoryCredentialStore()).isSigningIn)
        #expect(!model(InMemoryCredentialStore(saved)).isSigningIn)
    }

    @Test func aFailedOrCancelledChangeKeepsTheAccount() async {
        let store = InMemoryCredentialStore(saved)
        let connection = model(store)
        connection.changeAccount()
        #expect(connection.isSigningIn && connection.username == "me")
        connection.username = "other"
        await connection.signIn()
        #expect(connection.isSigningIn && store.load() == saved)
        await connection.cancelSignIn()
        // The server is merely unreachable: no reason to ask for a password.
        #expect(!connection.isSigningIn && connection.username == "me")
    }

    @Test func signingOutForgetsTheAccount() {
        let store = InMemoryCredentialStore(saved)
        let connection = model(store)
        connection.signOut()
        #expect(connection.isSigningIn && connection.secret.isEmpty && store.load() == nil)
    }
}
