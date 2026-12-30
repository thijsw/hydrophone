import SwiftUI

/// Finds artists, albums and songs.
struct SearchView: View {
    @State private var query = ""

    var body: some View {
        Group {
            if query.isEmpty {
                ContentUnavailableView("Search Your Library", systemImage: "magnifyingglass",
                                       description: Text("Find artists, albums and songs."))
            } else {
                SearchLoader(query: query, content: page)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.page)
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Artists, albums and songs")
        .autocorrectionDisabled()
    }

    private func page(_ results: LibraryModel.SearchResults) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if !results.artists.isEmpty {
                    Shelf(title: "Artists") {
                        ForEach(results.artists) { ArtistTile(artist: $0) }
                    }
                }
                if !results.albums.isEmpty {
                    Shelf(title: "Albums") {
                        ForEach(results.albums) { AlbumTile(album: $0, subtitle: $0.artist ?? "—").frame(width: 140) }
                    }
                }
                if !results.songs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle("Songs")
                        SongList(songs: results.songs)
                    }
                }
            }
            .pageMargins().padding(.vertical, 8)
        }
        .scrollDismissesKeyboard(.immediately)
    }
}
