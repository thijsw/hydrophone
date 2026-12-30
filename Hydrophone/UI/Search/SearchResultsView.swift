import SwiftUI

/// What the search field found: artists, albums and songs, the best matches
/// first.
struct SearchResultsView: View {
    let query: String

    var body: some View {
        SearchLoader(query: query, content: page).navigationTitle("Search")
    }

    private func page(_ results: LibraryModel.SearchResults) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !results.artists.isEmpty {
                    Shelf(title: "Artists") {
                        ForEach(results.artists) { ArtistTile(artist: $0) }
                    }
                }
                if !results.albums.isEmpty { AlbumShelf(albums: results.albums) }
                if !results.songs.isEmpty {
                    SongsSection(tracks: results.songs, columns: [.title, .artist, .album, .quality, .time],
                                 autosaveKey: "search")
                }
            }
            .padding(.vertical, 24)
        }
    }
}
