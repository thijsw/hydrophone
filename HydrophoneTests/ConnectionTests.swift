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

    @Test func aWebPageIsNotReportedAsABrokenAnswer() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WebPageStub.self]
        let client = SubsonicClient(credentials: InMemoryCredentialStore(saved),
                                    session: URLSession(configuration: configuration))
        await #expect(throws: SubsonicError.webPage) { try await client.ping() }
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

/// Answers every request with a web page, like a login page in front of the server.
private final class WebPageStub: URLProtocol {
    override static func canInit(with _: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                             headerFields: ["Content-Type": "text/html; charset=utf-8"])
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("<!doctype html><title>Sign in</title>".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
