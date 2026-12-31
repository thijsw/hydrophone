import Foundation

/// The part of the app that works without a window: the services and the models
/// on top of them, wired together. Each app has one for as long as it runs, and
/// puts its screens on it. CarPlay can start the iPhone app without showing
/// any, so nothing here may depend on a view.
@MainActor
final class Session {
    /// Now-playing source of truth (track, queue, position, transport state).
    let player: PlayerModel
    /// Library browsing state (albums/artists/songs/genres/stars).
    let library: LibraryModel
    /// Server connection + authentication state.
    let connection: ConnectionModel
    /// Radio, shuffles and whole albums, put together and played.
    let mixes: MixModel

    let credentials: CredentialStore
    let playback: PlaybackService
    private let client: SubsonicClient

    /// Called after everything of the previous server or account is gone.
    var onAccountChange: (() -> Void)?

    init() {
        let credentials = launchCredentialStore()
        let client = SubsonicClient(credentials: credentials)
        let notices = Notices()
        self.credentials = credentials
        self.client = client
        playback = PlaybackService(client: client)
        connection = ConnectionModel(client: client, credentials: credentials, notices: notices)
        library = LibraryModel(client: client, notices: notices)
        // Both best-effort: a failed scrobble or save never surfaces.
        player = PlayerModel(playback: playback, nowPlaying: NowPlayingCenter(), notices: notices,
                             scrobbler: { id, submission in
            _ = try? await client.sendStatus(.scrobble(id: id, submission: submission))
        }, queueStore: { snapshot in
            _ = try? await client.sendStatus(.savePlayQueue(
                ids: snapshot.songIds, current: snapshot.currentId, positionMs: snapshot.positionMs))
        })
        mixes = MixModel(library: library, player: player)

        player.remember(in: .standard)
        connection.onScanFinished = { [weak library] in await library?.refresh() }

        // Another server or account: nothing loaded or queued exists there.
        connection.onAccountChange = { [weak self] in
            self?.player.clearAll()
            self?.library.reset()
            self?.onAccountChange?()
        }

        // Give the shared artwork cache access to the authenticated client, and
        // scope it to the current server so artwork never mixes across servers.
        ArtworkCache.shared.client = client
        ArtworkCache.shared.setServer(baseURL: credentials.load()?.baseURL)

        // Bring back the last session's queue (paused; never interrupts).
        Task { await restorePlayQueue() }
    }

    /// Fetch the server-saved play queue and hand it to the player, restored
    /// paused at the saved playhead. Silently does nothing when no server is
    /// configured, the server has no saved queue, or playback already started.
    private func restorePlayQueue() async {
        player.isRestoring = true
        defer { player.isRestoring = false }
        guard await client.isConfigured,
              let saved = try? await client.object(.playQueue, as: PlayQueue.self),
              let entries = saved.entry, !entries.isEmpty else { return }
        let index = saved.current
            .flatMap { id in entries.firstIndex { $0.id == id } } ?? 0
        let position = TimeInterval(saved.position ?? 0) / 1000
        player.cue(entries, at: index, position: position)
    }
}
