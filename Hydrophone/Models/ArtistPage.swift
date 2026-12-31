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

    var albums: [Album] { albumsState.value ?? [] }

    /// "12 albums · 140 songs"
    var summary: String {
        let songs = albums.reduce(0) { $0 + ($1.songCount ?? 0) }
        return "\(albumCount(albums.count)) · \(songCount(songs))"
    }

    /// Each part shows as it arrives: the biography can take the server a while.
    func load(_ artist: Artist, from library: LibraryModel) async {
        // Coming back to the page keeps what it shows.
        if !albumsState.isLoaded { albumsState = .loading }
        async let info = library.artistInfo(id: artist.id)
        async let topSongs = library.topSongs(artist: artist.name, count: 5)
        do throws(SubsonicError) {
            albumsState = .loaded(try await library.albums(forArtist: artist.id))
        } catch {
            albumsState = .failed(error.userMessage)
        }
        self.topSongs = await topSongs
        self.info = await info
    }
}
