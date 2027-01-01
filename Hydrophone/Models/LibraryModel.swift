import Foundation
import Observation
import os

/// Observable library-browsing state. Loads albums/artists/songs/genres from
/// the server with pagination and holds them in memory for the session: the
/// app needs the server to play anything, so there is no metadata cache.
@MainActor
@Observable
final class LibraryModel {
    enum Load<T: Sendable>: Sendable {
        case idle
        case loading
        case loaded(T)
        case failed(String)

        var isLoading: Bool { if case .loading = self { true } else { false } }
        /// What was loaded, if it was.
        var value: T? { if case let .loaded(value) = self { value } else { nil } }
        var isLoaded: Bool { value != nil }
    }

    private(set) var albums: [Album] = []
    private(set) var albumsState: Load<Void> = .idle
    private var albumOffset = 0
    private var albumsExhausted = false
    /// Identifies the current listing, so a page requested for a previous
    /// sort, filter or server can't land in this one.
    private var albumRequest = 0
    var albumSortType = "alphabeticalByName"
    private(set) var albumFilter: AlbumFilter = .none

    /// Albums-grid filter. Genre and year are `getAlbumList2` list types, so
    /// an active filter replaces the sort order server-side (issue #9).
    enum AlbumFilter: Hashable {
        case none
        case genre(String)
        case years(from: Int, through: Int)
    }

    private(set) var artists: [Artist] = []
    private(set) var artistsState: Load<Void> = .idle

    private(set) var genres: [Genre] = []

    // Loaded by LibraryModel+Songs.
    var songs: [Song] = []
    var songsState: Load<Void> = .idle
    /// How many songs have come in while loading.
    var songsReceived = 0
    /// The server can't list everything: `songs` is a random selection.
    var songsAreSample = false
    /// Lasts while the app runs, so going back to Songs finds it as it was.
    var songFilter = SongFilter()

    private(set) var starredSongs: [Song] = []
    private(set) var starredAlbums: [Album] = []
    /// O(1) lookup mirror of `starredSongs`, rebuilt on every reload.
    private var starredSongIDs: Set<String> = []
    /// Optimistic star state (id → starred), shown until the write and the
    /// reconciling reload round-trip. All star surfaces read through
    /// `isStarred`, so a tap flips everywhere at once.
    private var starOverrides: [String: Bool] = [:]
    private var albumStarOverrides: [String: Bool] = [:]

    // Home shelves (getAlbumList2 list types).
    private(set) var homeNewest: [Album] = []
    private(set) var homeRecent: [Album] = []
    private(set) var homeFrequent: [Album] = []
    private(set) var homeRandom: [Album] = []
    private(set) var homeState: Load<Void> = .idle
    private var homeLoaded: Date?

    // Internal setter (not private): playlist CRUD lives in
    // LibraryModel+Playlists.swift.
    var playlists: [Playlist] = []
    /// The server has said which there are, if any.
    var arePlaylistsLoaded = false

    static let pageSize = 100

    // Internal (not private): LibraryModel+Playlists.swift sends through it.
    let client: SubsonicClient
    let notices: Notices

    init(client: SubsonicClient, notices: Notices = Notices()) {
        self.client = client
        self.notices = notices
    }

    /// Bumped by `reset()`, so views know to load again.
    private(set) var epoch = 0
    /// The same for what lists the library: albums, artists, songs and genres.
    /// Also bumped when the server has new music.
    private(set) var catalog = 0

    /// Have albums, artists, songs and genres load again.
    private func forgetCatalog() {
        catalog += 1
        albumRequest += 1
        songs = []
        songsState = .idle
        songsReceived = 0
        songsAreSample = false
        albums = []
        albumOffset = 0
        albumsExhausted = false
        albumsState = .idle
        artists = []
        artistsState = .idle
        genres = []
    }

    /// The server went through its music again.
    func refresh() async {
        forgetCatalog()
        await reloadHome()
        await reloadPlaylists()
    }

    /// Forget everything: the app moved to another server or account.
    func reset() {
        epoch += 1
        forgetCatalog()
        songFilter = SongFilter()
        albumFilter = .none
        playlists = []
        arePlaylistsLoaded = false
        starredSongs = []
        starredAlbums = []
        starredSongIDs = []
        starOverrides = [:]
        albumStarOverrides = [:]
        starredState = .idle
        homeNewest = []
        homeRecent = []
        homeFrequent = []
        homeRandom = []
        homeState = .idle
    }

    // MARK: - Albums (paginated)

    func loadAlbumsIfNeeded() async {
        // Retry when empty (unless a request is already in flight), so a transient
        // failure (e.g. a network timeout) doesn't blank the grid until relaunch.
        guard albums.isEmpty else { return }
        await loadMoreAlbums()
    }

    func loadMoreAlbums() async {
        guard !albumsExhausted, !albumsState.isLoading else { return }
        let request = albumRequest
        albumsState = .loading
        do {
            let page = try await client.list(albumPage(of: albumSortType, size: Self.pageSize, offset: albumOffset),
                                             of: Album.self)
            guard request == albumRequest else { return }
            albums.append(contentsOf: page)
            albumOffset += page.count
            albumsExhausted = page.count < Self.pageSize
            albumsState = .loaded(())
        } catch {
            guard request == albumRequest else { return }
            albumsState = .failed(error.userMessage)
            Self.log.error("album load failed: \(error.userMessage)")
        }
    }

    /// Best-effort list fetch: failures resolve to `[]` (views show their
    /// empty states instead of an error). Internal: also used by
    /// LibraryModel+Browsing.
    func fetchList<Element: SubsonicListElement>(_ endpoint: Endpoint) async -> [Element] {
        (try? await client.list(endpoint, of: Element.self)) ?? []
    }

    /// Albums in the current filter, or else of `type`. Filters are list
    /// *types* in the API, so an active one takes over from the sort.
    func albumPage(of type: String, size: Int, offset: Int = 0) -> Endpoint {
        switch albumFilter {
        case .none:
            .albumList2(type: type, size: size, offset: offset)
        case let .genre(name):
            .albumList2(type: "byGenre", size: size, offset: offset, genre: name)
        case let .years(from, through):
            .albumList2(type: "byYear", size: size, offset: offset, fromYear: from, toYear: through)
        }
    }

    private static let log = Logger(subsystem: "app.hydrophone", category: "library")

    func changeAlbumSort(to type: String) async {
        albumSortType = type
        await reloadAlbums()
    }

    func changeAlbumFilter(to filter: AlbumFilter) async {
        guard filter != albumFilter else { return }
        albumFilter = filter
        await reloadAlbums()
    }

    private func reloadAlbums() async {
        albumRequest += 1
        albums = []
        albumOffset = 0
        albumsExhausted = false
        albumsState = .idle
        await loadMoreAlbums()
    }

    // MARK: - Artists

    func loadArtistsIfNeeded() async {
        guard artists.isEmpty, !artistsState.isLoading else { return }
        let request = catalog
        artistsState = .loading
        do {
            let index = try await client.list(.artists, of: ArtistIndex.self)
            guard request == catalog else { return }
            artists = index.flatMap { $0.artist ?? [] }
            artistsState = .loaded(())
        } catch {
            guard request == catalog else { return }
            artistsState = .failed(error.userMessage)
            Self.log.error("artist load failed: \(error.userMessage)")
        }
    }

    /// A fresh random batch for whole-library shuffle (Shuffle Library).
    /// Best-effort: an empty result simply leaves playback untouched.
    func randomBatch(size: Int = 500) async -> [Song] {
        await fetchList(.randomSongs(size: size))
    }

    // MARK: - Genres

    private var genresLoading = false

    func loadGenresIfNeeded() async {
        // Two appearances of the Albums page can overlap.
        guard genres.isEmpty, !genresLoading else { return }
        genresLoading = true
        defer { genresLoading = false }
        do {
            genres = try await client.list(.genres, of: Genre.self)
                .sorted { $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }
        } catch {
            genres = []
        }
    }

    // MARK: - Starred

    /// Loaded once: someone without stars would otherwise refetch on every
    /// appearance.
    private(set) var starredState: Load<Void> = .idle

    func loadStarredIfNeeded() async {
        switch starredState {
        case .loading, .loaded: return
        case .idle, .failed: starredState = .loading
        }
        await reloadStarred()
    }

    @discardableResult
    func reloadStarred() async -> Bool {
        let request = epoch
        do {
            let starred = try await client.object(.starred2, as: StarredContent.self)
            // Another server or account by now.
            guard request == epoch else { return false }
            starredAlbums = starred.album ?? []
            starredSongs = starred.song ?? []
            starredSongIDs = Set(starredSongs.map(\.id))
            starredState = .loaded(())
            return true
        } catch {
            // What was loaded before stays.
            if request == epoch, !starredState.isLoaded { starredState = .failed(error.userMessage) }
            return false
        }
    }

    // MARK: - Search

    struct SearchResults: Sendable {
        var artists: [Artist] = []
        var albums: [Album] = []
        var songs: [Song] = []
        var isEmpty: Bool { artists.isEmpty && albums.isEmpty && songs.isEmpty }
    }

    func search(_ query: String) async throws(SubsonicError) -> SearchResults {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SearchResults() }
        let found = try await client.object(
            .search3(query: trimmed, songCount: 50, songOffset: 0, albumCount: 20, artistCount: 20),
            as: SearchContent.self
        )
        return SearchResults(artists: found.artist ?? [], albums: found.album ?? [], songs: found.song ?? [])
    }
}

// MARK: - Starring (optimistic)

extension LibraryModel {
    /// Star state for display: optimistic override > server truth once the
    /// starred list is loaded > the row's own (possibly stale) flag before it.
    func isStarred(_ song: Song) -> Bool {
        if let pending = starOverrides[song.id] { return pending }
        return starredState.isLoaded ? starredSongIDs.contains(song.id) : song.isStarred
    }

    func isStarred(album: Album) -> Bool {
        if let pending = albumStarOverrides[album.id] { return pending }
        return starredState.isLoaded ? starredAlbums.contains { $0.id == album.id } : album.isStarred
    }

    /// Changes whenever any star display state can change. Value-type views
    /// (the AppKit-backed track table) take it as plain data so a toggle
    /// re-renders them even though rows read stars through a closure.
    var starSignature: Int {
        var hasher = Hasher()
        hasher.combine(starredState.isLoaded)
        hasher.combine(starredSongIDs)
        hasher.combine(starOverrides)
        return hasher.finalize()
    }

    /// Star/unstar songs optimistically: the star flips immediately, the
    /// writes go out, and one reload reconciles. A refused write rolls its
    /// override back; a failed reload keeps overrides for accepted writes.
    func setStarred(_ starred: Bool, songIds: [String]) async {
        guard !songIds.isEmpty else { return }
        for id in songIds { starOverrides[id] = starred }
        for id in songIds {
            do {
                _ = try await client.sendStatus(.star(id: id, starred: starred))
            } catch {
                starOverrides[id] = nil
                notices.fail(starred ? "Can’t star the song" : "Can’t remove the star", error.userMessage)
            }
        }
        if await reloadStarred() {
            for id in songIds { starOverrides[id] = nil }
        }
    }

    func setAlbumStarred(_ starred: Bool, albumId: String) async {
        albumStarOverrides[albumId] = starred
        do {
            _ = try await client.sendStatus(.star(id: albumId, kind: .album, starred: starred))
        } catch {
            albumStarOverrides[albumId] = nil
            notices.fail(starred ? "Can’t star the album" : "Can’t remove the star", error.userMessage)
        }
        if await reloadStarred() { albumStarOverrides[albumId] = nil }
    }

    /// Toggle one song's star from anywhere (⌘L); loads the stars first so
    /// the flip is truthful.
    func toggleStarred(_ song: Song) async {
        await loadStarredIfNeeded()
        await setStarred(!isStarred(song), songIds: [song.id])
    }
}

// MARK: - Home shelves

extension LibraryModel {
    func loadHomeIfNeeded() async {
        if homeState.isLoaded, let homeLoaded, Date.now.timeIntervalSince(homeLoaded) < 600 { return }
        await reloadHome(isAsked: false)
    }

    /// The four groups load concurrently. The newest albums are there on any
    /// server with music, so they decide whether loading worked; another group
    /// the server can't provide stays empty (the view hides it). Unless `isAsked`
    /// for, the random albums stay: they'd change while being looked at.
    func reloadHome(isAsked: Bool = true) async {
        guard !homeState.isLoading else { return }
        let request = epoch
        let (previous, shown) = (homeNewest, homeRandom)
        homeState = .loading
        async let recent = albumList(type: "recent")
        async let frequent = albumList(type: "frequent")
        async let random = isAsked || shown.isEmpty ? albumList(type: "random") : shown
        let result: Load<Void>
        var newest: [Album] = []
        do {
            newest = try await client.list(.albumList2(type: "newest", size: 20, offset: 0), of: Album.self)
            result = .loaded(())
        } catch {
            result = .failed(error.userMessage)
        }
        let others = await (recent, frequent, random)
        // Another server or account by now.
        guard request == epoch else { return }
        if result.isLoaded {
            homeNewest = newest
            (homeRecent, homeFrequent, homeRandom) = others
            homeLoaded = .now
            // New music, so the lists are out of date, too.
            if !previous.isEmpty, previous.first?.id != newest.first?.id { forgetCatalog() }
        } else if case let .failed(message) = result, !previous.isEmpty {
            // What was loaded before stays.
            homeState = .loaded(())
            if isAsked, !Task.isCancelled { notices.fail("Can’t refresh", message) }
            return
        }
        homeState = result
    }

    /// Re-roll just the Random shelf (the Home view's refresh button).
    func rerollRandomAlbums() async {
        let picks = await albumList(type: "random")
        if !picks.isEmpty { homeRandom = picks }
    }

    private func albumList(type: String) async -> [Album] {
        await fetchList(.albumList2(type: type, size: 20, offset: 0))
    }
}
