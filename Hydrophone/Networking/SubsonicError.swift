import Foundation

/// Typed errors surfaced by `SubsonicClient`.
enum SubsonicError: Error, Sendable, Equatable {
    case notConfigured
    case invalidURL
    case transport(String)
    case http(status: Int)
    case decoding(String)
    /// A web page came back: a wrong address, or a login page in front of the server.
    case webPage
    /// A Subsonic API-level failure carrying the server's error code + message.
    case api(code: Int, message: String)

    /// Whether the error indicates the user must re-authenticate.
    var isAuthFailure: Bool {
        if case let .api(code, _) = self {
            return [40, 41, 44, 50].contains(code)
        }
        return false
    }

    /// Map a URLSession failure to `.transport`. The ATS cleartext block gets
    /// an actionable message: local plain HTTP is allowed via the
    /// NSAllowsLocalNetworking exception (Info.plist), but a non-local
    /// `http://` host is refused by the system and the raw error is cryptic.
    static func transport(from error: any Error) -> SubsonicError {
        if (error as? URLError)?.code == .appTransportSecurityRequiresSecureConnection {
            return .transport("""
            Plain HTTP only works for servers on your own network. \
            Use an https:// address, or a local one \
            (an IP like 192.168.1.10 or a name like nas.local) for a home server.
            """)
        }
        return .transport(error.localizedDescription)
    }

    var userMessage: String {
        switch self {
        case .notConfigured: return "Sign in to your server first."
        case .invalidURL: return "The server address is not a valid URL."
        case let .transport(message): return "Could not reach the server: \(message)"
        case let .http(status): return "The server returned HTTP \(status)."
        case let .decoding(message): return "Unexpected response from the server: \(message)"
        case .webPage: return """
            This address opens a website, not a music server. Check the address, \
            or whether a sign-in page is in front of the server.
            """
        case .api(code: 40, _): return "Wrong username or password."
        case .api(code: 44, _): return "The server doesn’t know this API key."
        case let .api(code, message): return "Server error \(code): \(message)"
        }
    }
}
