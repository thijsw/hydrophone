import Foundation
import Observation

/// Observable server-connection + authentication state. Backs the sign-in
/// screen and Settings.
@MainActor
@Observable
final class ConnectionModel {
    enum State: Equatable {
        case unconfigured
        case connecting
        case connected(ServerInfo)
        case failed(String)
    }

    private(set) var state: State = .unconfigured

    var isConnected: Bool {
        if case .connected = state { return !isSigningIn }
        return false
    }

    /// The main window shows the sign-in form in place of the library.
    private(set) var isSigningIn: Bool

    // The sign-in form.
    var serverAddress: String = ""
    var username: String = ""
    var secret: String = ""
    var authMethod: ServerCredentials.AuthMethod = .tokenSalt

    /// Transcoding preferences (persisted in UserDefaults, applied at stream time).
    var transcodeEnabled: Bool { didSet { persistTranscodePrefs() } }
    var transcodeFormat: String { didSet { persistTranscodePrefs() } }
    var transcodeMaxBitRate: Int { didSet { persistTranscodePrefs() } }

    /// What the server sends: a format to convert to, or nil for the original file.
    var streamFormat: String? {
        get { transcodeEnabled ? transcodeFormat : nil }
        set {
            transcodeEnabled = newValue != nil
            if let newValue { transcodeFormat = newValue }
        }
    }

    /// Called when the saved account changes (another server or user, or
    /// disconnected), before the new state is published.
    @ObservationIgnored var onAccountChange: (() -> Void)?

    private let client: SubsonicClient
    private let credentials: CredentialStore

    init(client: SubsonicClient, credentials: CredentialStore) {
        self.client = client
        self.credentials = credentials

        let defaults = UserDefaults.standard
        self.transcodeEnabled = defaults.bool(forKey: "transcodeEnabled")
        self.transcodeFormat = defaults.string(forKey: "transcodeFormat") ?? "mp3"
        self.transcodeMaxBitRate = defaults.integer(forKey: "transcodeMaxBitRate") == 0
            ? 320 : defaults.integer(forKey: "transcodeMaxBitRate")

        isSigningIn = credentials.load() == nil
        fillForm() // verified later, by refresh()
    }

    /// Put the saved account in the form.
    private func fillForm() {
        guard let saved = credentials.load() else { return }
        serverAddress = saved.baseURL.absoluteString
        username = saved.username
        secret = saved.secret
        authMethod = saved.authMethod
    }

    var isConfigured: Bool { credentials.load() != nil }

    /// Everything the form asks for is filled in.
    var isFormComplete: Bool {
        !serverAddress.isEmpty && !secret.isEmpty && (authMethod == .apiKey || !username.isEmpty)
    }

    func toggleAuthMethod() {
        authMethod = authMethod == .apiKey ? .tokenSalt : .apiKey
        secret = ""
    }

    /// Fill in Navidrome's public demo server.
    func useDemo() {
        serverAddress = "https://demo.navidrome.org"
        authMethod = .tokenSalt
        username = "demo"
        secret = "demo"
    }

    /// Build credentials from the current form, or nil if the form is invalid.
    private func formCredentials() -> ServerCredentials? {
        guard let url = Self.normalizedBaseURL(from: serverAddress) else { return nil }
        // An API key says by itself whose it is.
        return ServerCredentials(baseURL: url, username: authMethod == .apiKey ? "" : username,
                                 secret: secret, authMethod: authMethod)
    }

    /// Normalize a user-entered server address into a clean API base URL:
    /// assume `https://` when no scheme is given, and drop query/fragment, any
    /// trailing slash, and Navidrome's `/app` web-UI suffix (a common
    /// copy-from-browser mistake that would make requests 404). A legitimate
    /// reverse-proxy subpath (e.g. `/navidrome`) is preserved.
    static func normalizedBaseURL(from raw: String) -> URL? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard var comps = URLComponents(string: text), comps.scheme != nil, comps.host != nil else {
            return nil
        }
        comps.query = nil
        comps.fragment = nil
        var path = comps.path
        while path.hasSuffix("/") { path.removeLast() }
        if path.hasSuffix("/app") { path.removeLast("/app".count) }
        while path.hasSuffix("/") { path.removeLast() }
        comps.path = path
        return comps.url
    }

    /// Try the form, and keep the account when the server accepts it.
    func signIn() async {
        guard let (candidate, info) = await verifyForm() else { return }
        do {
            let previous = credentials.load()
            try credentials.save(candidate)
            // Re-scope the artwork cache to the (possibly new) server.
            ArtworkCache.shared.setServer(baseURL: candidate.baseURL)
            if previous?.isSameAccount(as: candidate) != true { onAccountChange?() }
            state = .connected(info)
            isSigningIn = false
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Check the form and try it on the server, reporting failures via `state`.
    private func verifyForm() async -> (ServerCredentials, ServerInfo)? {
        guard let candidate = formCredentials() else {
            state = .failed("That isn’t a valid server address.")
            return nil
        }
        state = .connecting
        do {
            return (candidate, try await client.testConnection(candidate))
        } catch {
            state = Task.isCancelled ? .unconfigured : .failed(error.userMessage)
            return nil
        }
    }

    /// Re-verify already-saved credentials (e.g. at launch).
    func refresh() async {
        guard isConfigured else { state = .unconfigured; return }
        state = .connecting
        do {
            let info = try await client.ping()
            state = .connected(info)
        } catch {
            state = .failed(error.userMessage)
            // Such as a password changed on the server.
            if error.isAuthFailure { isSigningIn = true }
        }
    }

    /// Show the form with the current account, which stays until another
    /// sign-in succeeds.
    func changeAccount() {
        fillForm()
        isSigningIn = true
    }

    func cancelSignIn() async {
        fillForm()
        isSigningIn = false
        await refresh()
    }

    func signOut() {
        try? credentials.clear()
        secret = ""
        ArtworkCache.shared.setServer(baseURL: nil)
        onAccountChange?()
        state = .unconfigured
        isSigningIn = true
    }

    /// Feedback from the last library-scan trigger (shown in Settings).
    private(set) var scanMessage: String?

    /// Ask the server to rescan its music folders. The scan itself runs
    /// server-side and asynchronously; this only kicks it off.
    func startLibraryScan() async {
        scanMessage = "Requesting scan…"
        do {
            let status = try await client.object(.startScan, as: ScanStatus.self)
            let count = status.count.map { " — \($0) items" } ?? ""
            scanMessage = (status.scanning ? "Scanning" : "Scan finished") + count
        } catch {
            scanMessage = error.userMessage
        }
    }

    private func persistTranscodePrefs() {
        TranscodePrefs(format: streamFormat, maxBitRate: transcodeMaxBitRate).save(for: .regular)
    }
}
