import AppKit
import Foundation
import Observation

/// Top-level composition root. Owns the long-lived services and the observable
/// view models, and wires them together. Injected into the environment by
/// `HydrophoneApp`.
@MainActor
@Observable
final class AppModel {
    /// Now-playing source of truth (track, queue, position, transport state).
    let player: PlayerModel

    /// Library browsing state (albums/artists/songs/genres/stars).
    let library: LibraryModel

    /// Server connection + authentication state.
    let connection: ConnectionModel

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
        guard let id = player.currentTrack?.albumId else { return }
        Task { if let album = await library.album(id: id) { navigator.openAlbum(album) } }
    }

    /// True while a mix is being assembled: the fetches take a moment.
    private(set) var isPreparingMix = false

    /// Fetch tracks and play them. One at a time, so an impatient second click
    /// can't stack another mix on the first; an empty mix changes nothing.
    /// `inOrder` switches shuffle off, for mixes whose order is the point.
    private func playMix(inOrder: Bool = true, _ fetch: @escaping () async -> [Song],
                         from start: @escaping ([Song]) -> Int = { _ in 0 }) {
        guard !isPreparingMix else { return }
        isPreparingMix = true
        Task {
            defer { isPreparingMix = false }
            let tracks = await fetch()
            guard !tracks.isEmpty else { return }
            if inOrder { player.shuffle = false }
            player.play(tracks: tracks, startAt: start(tracks))
        }
    }

    /// Controls → Shuffle Library: a big random sample of the whole library.
    func shuffleLibrary() {
        playMix(inOrder: false) { await self.library.randomBatch() }
    }

    /// Start Radio from a song: the seed plays first, followed by the
    /// server's similar-songs mix (sonicSimilarity-backed on newer
    /// Navidrome). Falls back to the artist's mix when the song itself has
    /// no similarity data.
    func startRadio(from song: Song) {
        playMix {
            var mix = await self.library.similarSongs(id: song.id)
            if mix.isEmpty, let artistId = song.artistId {
                mix = await self.library.similarSongs(id: artistId)
            }
            if mix.isEmpty, let artistId = song.artistId {
                mix = await self.artistShuffle(artistId: artistId)
            }
            return [song] + mix.filter { $0.id != song.id }
        }
    }

    /// Artist radio: a similar-songs mix seeded by the artist, falling back
    /// to the server's top songs, then to a shuffle of the artist's own
    /// tracks — so the button always plays something, even on servers
    /// without a metadata agent (e.g. the demo server).
    func startRadio(from artist: Artist) {
        playMix {
            var mix = await self.library.similarSongs(id: artist.id)
            if mix.isEmpty { mix = await self.library.topSongs(artist: artist.name) }
            if mix.isEmpty { mix = await self.artistShuffle(artistId: artist.id) }
            return mix
        }
    }

    /// The artist's own tracks, shuffled (capped at 10 albums to bound the
    /// number of requests).
    private func artistShuffle(artistId: String) async -> [Song] {
        let albums = ((try? await library.albums(forArtist: artistId)) ?? []).shuffled().prefix(10)
        return await library.songs(forAlbums: Array(albums)).shuffled()
    }

    /// Albums to play at once, to bound the number of requests.
    private static let albumLimit = 30

    /// Play albums front to back, or all their songs mixed.
    func play(albums: [Album], shuffled: Bool = false) {
        let some = Array((shuffled ? albums.shuffled() : albums).prefix(Self.albumLimit))
        playMix {
            let tracks = await self.library.songs(forAlbums: some)
            return shuffled ? tracks.shuffled() : tracks
        }
    }

    /// Controls → Shuffle Albums and the Albums-grid shuffle: whole albums
    /// back-to-back in random order (the gapless-friendly shuffle), honoring
    /// the grid's genre/decade filter.
    func shuffleAlbums() {
        playMix { await self.library.songs(forAlbums: await self.library.randomAlbums()) }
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
            playMix { [self] in await songs(of: item) } from: { list in
                guard case let .song(song) = item else { return 0 }
                return list.firstIndex { $0.id == song.id } ?? 0
            }
        case .playNext, .enqueue:
            Task {
                let songs = if case let .song(song) = item { [song] } else { await songs(of: item) }
                if action == .playNext { player.playNext(songs) } else { player.enqueue(songs) }
            }
        }
        return true
    }

    private func open(_ item: QuickSearch.Item) {
        switch item {
        case let .album(album): navigator.openAlbum(album)
        case let .artist(artist): navigator.openArtist(artist)
        case let .playlist(playlist): navigator.open(.playlist(id: playlist.id))
        case let .song(song):
            guard let id = song.albumId else { return }
            Task { if let album = await library.album(id: id) { navigator.openAlbum(album) } }
        case .command: break
        }
    }

    /// A song brings its album along, to play on.
    private func songs(of item: QuickSearch.Item) async -> [Song] {
        switch item {
        case let .album(album): return await library.songs(forAlbum: album.id)
        case let .artist(artist):
            let albums = (try? await library.albums(forArtist: artist.id)) ?? []
            return await library.songs(forAlbums: Array(albums.prefix(Self.albumLimit)))
        case let .playlist(playlist): return (try? await library.playlist(id: playlist.id))?.entry ?? []
        case let .song(song):
            guard let id = song.albumId else { return [song] }
            let album = await library.songs(forAlbum: id)
            return album.contains { $0.id == song.id } ? album : [song]
        case .command: return []
        }
    }

    // Services (not observed directly by views).
    let credentials: CredentialStore
    let client: SubsonicClient
    let playback: PlaybackService
    let nowPlaying: NowPlayingCenter

    init() {
        let credentials = Self.makeCredentialStore()
        let client = SubsonicClient(credentials: credentials)
        let playback = PlaybackService(client: client)
        let nowPlaying = NowPlayingCenter()

        self.credentials = credentials
        self.client = client
        self.playback = playback
        self.nowPlaying = nowPlaying
        self.connection = ConnectionModel(client: client, credentials: credentials)
        self.library = LibraryModel(client: client)
        let output = OutputModel { uid in Task { await playback.setOutputDevice(uid: uid) } }
        self.output = output
        Task { await output.watch() }
        self.player = PlayerModel(playback: playback, nowPlaying: nowPlaying,
                                  scrobbler: { id, submission in
            // Best-effort: a failed scrobble should never surface in the UI.
            _ = try? await client.sendStatus(.scrobble(id: id, submission: submission))
        },
                                  queueStore: { snapshot in
            // Best-effort, like scrobbles: a failed save never surfaces.
            _ = try? await client.sendStatus(.savePlayQueue(
                ids: snapshot.songIds, current: snapshot.currentId,
                positionMs: snapshot.positionMs))
        })

        if credentials is KeychainCredentialStore { URLCache.removeLegacyStore() }

        // Another server or account: nothing loaded or queued exists there.
        connection.onAccountChange = { [library, player, navigator] in
            player.clearAll()
            library.reset()
            navigator.reset()
        }

        // Give the shared artwork cache access to the authenticated client, and
        // scope it to the current server so artwork never mixes across servers.
        ArtworkCache.shared.clientBox = ClientBox(client)
        ArtworkCache.shared.setServer(baseURL: credentials.load()?.baseURL)

        // Bring back the last session's queue (paused; never interrupts).
        Task { await restorePlayQueue() }
        // Final snapshot on quit — best-effort (pause/track-change saves are
        // the reliable ones; this catches the played-through-then-quit case).
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak player] _ in
            MainActor.assumeIsolated { player?.saveQueueIfNeeded(force: true) }
        }
    }

    /// Screenshot/dev harness (Debug builds only): when
    /// `HYDROPHONE_SCREENSHOT_SERVER/_USER/_PASS` are set in the environment,
    /// credentials live in an ephemeral in-memory store instead of the
    /// Keychain, so a run against a throwaway server can never disturb the
    /// real primary-server item.
    private static func makeCredentialStore() -> CredentialStore {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        // The app doubles as the unit tests' host: keep it off the user's real
        // server (and Keychain), so the suite is hermetic.
        if env["XCTestConfigurationFilePath"] != nil { return InMemoryCredentialStore() }
        // Fresh-start variant: empty in-memory store, so a demo recording can
        // walk the real onboarding/connect flow against a throwaway server.
        if env["HYDROPHONE_SCREENSHOT_FRESH"] == "1" {
            return InMemoryCredentialStore()
        }
        if let server = env["HYDROPHONE_SCREENSHOT_SERVER"],
           let url = URL(string: server),
           let user = env["HYDROPHONE_SCREENSHOT_USER"],
           let pass = env["HYDROPHONE_SCREENSHOT_PASS"] {
            return InMemoryCredentialStore(ServerCredentials(
                baseURL: url, username: user, secret: pass, authMethod: .tokenSalt))
        }
        #endif
        return KeychainCredentialStore()
    }

    /// Fetch the server-saved play queue and hand it to the player, restored
    /// paused at the saved playhead. Silently does nothing when no server is
    /// configured, the server has no saved queue, or playback already started.
    private func restorePlayQueue() async {
        guard await client.isConfigured,
              let saved = try? await client.object(.playQueue, as: PlayQueue.self),
              let entries = saved.entry, !entries.isEmpty else { return }
        let index = saved.current
            .flatMap { id in entries.firstIndex { $0.id == id } } ?? 0
        let position = TimeInterval(saved.position ?? 0) / 1000
        player.restoreQueue(entries, currentIndex: index, position: position)
    }
}
