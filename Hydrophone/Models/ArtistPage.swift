import Foundation
import Observation

/// What an artist's page shows besides the artist: their albums, most popular
/// songs, biography and similar artists.
@MainActor
@Observable
final class ArtistPage {
    private(set) var albumsState: LibraryModel.Load<[Album]> = .loading
    private(set) var topSongs: [Song] = []
    private(set) var info: ArtistInfo?
    /// The top songs are in, or too late to keep the albums waiting.
    private(set) var areTopSongsSettled = false
    private(set) var isInfoLoaded = false

    var albums: [Album] { albumsState.value ?? [] }

    /// "12 albums · 140 songs"
    var summary: String {
        let songs = albums.reduce(0) { $0 + ($1.songCount ?? 0) }
        return "\(albumCount(albums.count)) · \(songCount(songs))"
    }

    /// Everything is in.
    var isComplete: Bool { !albumsState.isLoading && areTopSongsSettled && isInfoLoaded }

    /// The server can take a while over the biography and the top songs, which
    /// it may have to look up elsewhere.
    func load(_ artist: Artist, from library: LibraryModel) async {
        // Coming back to the page keeps what it shows.
        if !albumsState.isLoaded { albumsState = .loading }
        async let info: Void = loadInfo(artist, from: library)
        async let topSongs: Void = loadTopSongs(artist, from: library)
        do throws(SubsonicError) {
            albumsState = .loaded(try await library.albums(forArtist: artist.id))
        } catch {
            albumsState = .failed(error.userMessage)
        }
        _ = await (info, topSongs)
    }

    private func loadInfo(_ artist: Artist, from library: LibraryModel) async {
        let loaded = await library.artistInfo(id: artist.id)
        if Task.isCancelled { return }
        info = loaded
        isInfoLoaded = true
    }

    private func loadTopSongs(_ artist: Artist, from library: LibraryModel) async {
        // The albums below them don't wait longer than this.
        let patience = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { areTopSongsSettled = true }
        }
        defer { patience.cancel() }
        let loaded = await library.topSongs(artist: artist.name, count: 5)
        if Task.isCancelled { return }
        topSongs = loaded
        areTopSongsSettled = true
    }
}
