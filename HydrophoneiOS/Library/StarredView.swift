import SwiftUI

/// Everything with a star: albums, then songs to play as one long playlist.
struct StarredView: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if library.starredSongs.isEmpty, library.starredAlbums.isEmpty {
                    switch library.starredState {
                    case .idle, .loading: LoadingIndicator().frame(maxWidth: .infinity).padding(.top, 120)
                    case .loaded:
                        ContentUnavailableView("Nothing Starred", systemImage: "star",
                                               description: Text("Songs and albums you star will appear here."))
                    case let .failed(message):
                        LoadFailedView(title: "Can’t Load Starred", message: message) {
                            Task { await library.loadStarredIfNeeded() }
                        }
                    }
                }
                if !library.starredAlbums.isEmpty {
                    Shelf(title: "Albums") {
                        ForEach(library.starredAlbums) {
                            AlbumTile(album: $0, subtitle: $0.artist ?? "—").frame(width: 140)
                        }
                    }
                }
                if !library.starredSongs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionTitle("Songs")
                        HStack(spacing: 10) { PlayShuffleButtons(tracks: library.starredSongs, isWide: true) }
                        SongList(songs: library.starredSongs)
                    }
                }
            }
            .pageMargins().padding(.vertical, 8)
        }
        .background(.page)
        .navigationTitle("Starred")
        .refreshable { await library.reloadStarred() }
        .task { await library.loadStarredIfNeeded() }
    }
}
