import SwiftUI

/// What the app can be told to do, from the menu bar or quick search (⌘K).
enum AppCommand: Hashable {
    case playPause, next, previous, star, showAlbum
    case shuffleLibrary, shuffleAlbums, toggleQueue, newPlaylist, updateLibrary
    case open(SidebarSelection)

    /// In the order quick search lists them.
    static let all: [AppCommand] = [
        .playPause, .next, .previous, .star, .showAlbum, .shuffleLibrary, .shuffleAlbums, .toggleQueue,
        .open(.home), .open(.albums), .open(.artists), .open(.songs), .open(.starred), .newPlaylist, .updateLibrary
    ]

    static let queueKey = "showUpNext"

    @MainActor // swiftlint:disable:next cyclomatic_complexity
    func title(in app: AppModel) -> String {
        switch self {
        case .playPause: app.player.isPlaying ? "Pause" : "Play"
        case .next: "Next"
        case .previous: "Previous"
        case .star: app.player.currentTrack.map(app.library.isStarred) == true ? "Unstar" : "Star"
        case .showAlbum: "Show Album in Library"
        case .shuffleLibrary: "Shuffle Library"
        case .shuffleAlbums: "Shuffle Albums"
        case .toggleQueue: UserDefaults.standard.bool(forKey: Self.queueKey) ? "Hide Queue" : "Show Queue"
        case .newPlaylist: "New Playlist…"
        case .updateLibrary: "Update Server Library"
        case let .open(section): "Go to \(section.rawValue.capitalized)"
        }
    }

    /// What it does, where the title alone doesn't say.
    @MainActor
    func detail(in app: AppModel) -> String? {
        switch self {
        case .playPause, .star: app.player.currentTrack?.title
        case .shuffleLibrary: "Play random songs"
        case .shuffleAlbums: "Play whole albums in random order"
        case .updateLibrary: "Look for new music on the server"
        default: nil
        }
    }

    var shortcut: KeyboardShortcut? {
        switch self {
        case .playPause: KeyboardShortcut(.space, modifiers: [])
        case .next: KeyboardShortcut(.rightArrow)
        case .previous: KeyboardShortcut(.leftArrow)
        case .star: KeyboardShortcut("l")
        case .showAlbum: KeyboardShortcut("l", modifiers: [.command, .shift])
        case .toggleQueue: KeyboardShortcut("u")
        case .newPlaylist: KeyboardShortcut("n")
        case .shuffleLibrary, .shuffleAlbums, .updateLibrary, .open: nil
        }
    }

    @MainActor
    func isEnabled(in app: AppModel) -> Bool {
        switch self {
        case .playPause, .next, .previous: app.player.currentTrack != nil
        case .star: app.player.currentTrack != nil && app.connection.isConnected
        case .showAlbum: app.player.currentTrack?.albumId != nil
        case .toggleQueue: app.player.hasNowPlayingContent
        case .shuffleLibrary, .shuffleAlbums: app.connection.isConnected && !app.mixes.isPreparing
        case .newPlaylist, .updateLibrary: app.connection.isConnected
        case .open: true
        }
    }

    @MainActor // swiftlint:disable:next cyclomatic_complexity
    func run(in app: AppModel) {
        switch self {
        case .playPause: app.player.togglePlayPause()
        case .next: app.player.next()
        case .previous: app.player.previous()
        case .star:
            guard let track = app.player.currentTrack else { return }
            Task { await app.library.toggleStarred(track) }
        case .showAlbum: app.showCurrentAlbum()
        case .shuffleLibrary: app.mixes.shuffleLibrary()
        case .shuffleAlbums: app.mixes.shuffleAlbums()
        case .toggleQueue:
            let defaults = UserDefaults.standard
            defaults.set(!defaults.bool(forKey: Self.queueKey), forKey: Self.queueKey)
        case .newPlaylist: app.requestNewPlaylist()
        // Progress shows in Settings → Connection.
        case .updateLibrary: Task { await app.connection.startLibraryScan() }
        case let .open(section): app.navigator.open(section)
        }
    }
}

extension KeyboardShortcut {
    /// As menus write it: "⇧⌘L".
    var label: String {
        let symbols: [(EventModifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let name = switch key {
        case .space: "Space"
        case .leftArrow: "←"
        case .rightArrow: "→"
        default: String(key.character).uppercased()
        }
        return symbols.filter { modifiers.contains($0.0) }.map(\.1).joined() + name
    }
}
