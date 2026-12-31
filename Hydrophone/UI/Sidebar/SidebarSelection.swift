import Foundation

/// What the sidebar can select.
enum SidebarSelection: Hashable {
    case home
    case albums
    case artists
    case songs
    case starred
    case playlist(id: String)
}

/// As a string, for the user defaults (see `Navigator`).
extension SidebarSelection: RawRepresentable {
    init?(rawValue: String) {
        switch rawValue {
        case "home": self = .home
        case "albums": self = .albums
        case "artists": self = .artists
        case "songs": self = .songs
        case "starred": self = .starred
        default:
            guard rawValue.hasPrefix("playlist:") else { return nil }
            self = .playlist(id: String(rawValue.dropFirst("playlist:".count)))
        }
    }

    var rawValue: String {
        switch self {
        case .home: "home"
        case .albums: "albums"
        case .artists: "artists"
        case .songs: "songs"
        case .starred: "starred"
        case .playlist(let id): "playlist:\(id)"
        }
    }
}
