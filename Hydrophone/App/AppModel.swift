import AppKit
import Foundation
import Observation

/// The Mac app: the session, and what its windows and menus share. Injected
/// into the environment by `HydrophoneApp`.
@MainActor
@Observable
final class AppModel {
    private let session = Session()
    var player: PlayerModel { session.player }
    var library: LibraryModel { session.library }
    var connection: ConnectionModel { session.connection }
    var mixes: MixModel { session.mixes }

    /// The output device: the ones there are and the one chosen.
    let output: OutputModel

    /// Where the main window is; the menus go back and forward through it.
    let navigator = Navigator()

    /// Bumped by File → New Playlist (⌘N); the sidebar observes it and opens
    /// its New Playlist prompt (a counter so repeat requests always fire).
    private(set) var newPlaylistRequests = 0

    func requestNewPlaylist() {
        newPlaylistRequests += 1
    }

    /// Quick search (⌘K) is open.
    var isQuickSearching = false

    /// The mini player is on screen; it keeps this up to date itself.
    var isMiniPlayerOpen = false

    /// Open the current track's album in the main window.
    func showCurrentAlbum() {
        openAlbum(id: player.currentTrack?.albumId)
    }

    /// For where only a song is at hand, which has no more than its album's id.
    func openAlbum(id: Album.ID?) {
        guard let id else { return }
        Task {
            guard let album = await library.album(id: id) else {
                return library.notices.fail("Can’t open the album", "The server didn’t send it.")
            }
            navigator.openAlbum(album)
        }
    }

    /// Do what was asked of an item in quick search. False if that item can't.
    func perform(_ action: QuickSearch.Action, on item: QuickSearch.Item) -> Bool {
        if case let .command(command) = item {
            guard action == .play else { return false }
            command.run(in: self)
            return true
        }
        switch action {
        case .open: open(item)
        case .play:
            mixes.play { [self] in await songs(of: item) } from: { list in
                guard case let .song(song) = item else { return 0 }
                return list.firstIndex { $0.id == song.id } ?? 0
            }
        case .playNext, .enqueue:
            mixes.queue(next: action == .playNext) { [self] in
                if case let .song(song) = item { [song] } else { await songs(of: item) }
            }
        }
        return true
    }

    private func open(_ item: QuickSearch.Item) {
        switch item {
        case let .album(album): navigator.openAlbum(album)
        case let .artist(artist): navigator.openArtist(artist)
        case let .playlist(playlist): navigator.open(.playlist(id: playlist.id))
        case let .song(song): openAlbum(id: song.albumId)
        case .command: break
        }
    }

    /// A song brings its album along, to play on.
    private func songs(of item: QuickSearch.Item) async -> [Song] {
        switch item {
        case let .album(album): return await library.songs(forAlbum: album.id)
        case let .artist(artist):
            let albums = (try? await library.albums(forArtist: artist.id)) ?? []
            return await library.songs(forAlbums: Array(albums.prefix(MixModel.albumLimit)))
        case let .playlist(playlist): return (try? await library.playlist(id: playlist.id))?.entry ?? []
        case let .song(song):
            guard let id = song.albumId else { return [song] }
            let album = await library.songs(forAlbum: id)
            return album.contains { $0.id == song.id } ? album : [song]
        case .command: return []
        }
    }

    init() {
        let playback = session.playback
        let output = OutputModel { uid in Task { await playback.setOutputDevice(uid: uid) } }
        self.output = output
        Task { await output.watch() }

        if session.credentials is KeychainCredentialStore { URLCache.removeLegacyStore() }
        session.onAccountChange = { [navigator] in navigator.reset() }

        // Final snapshot on quit — best-effort (pause/track-change saves are
        // the reliable ones; this catches the played-through-then-quit case).
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak player] _ in
            MainActor.assumeIsolated { player?.saveQueueIfNeeded(force: true) }
        }
    }
}
