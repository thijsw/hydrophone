import SwiftUI

/// Everything with a star: albums on a shelf, then the songs, to be played as
/// if they were one long playlist.
struct StarredView: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Group {
            if !library.starredSongs.isEmpty || !library.starredAlbums.isEmpty {
                page
            } else {
                switch library.starredState {
                case .idle, .loading: LoadingIndicator()
                case .loaded:
                    ContentUnavailableView("Nothing Starred", systemImage: "star",
                                           description: Text("Songs and albums you star will appear here."))
                case let .failed(message):
                    LoadFailedView(title: "Can’t Load Starred", message: message) {
                        Task { await library.loadStarredIfNeeded() }
                    }
                }
            }
        }
        .navigationTitle("Starred")
        .task { await library.loadStarredIfNeeded() }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .bottom, spacing: 8) {
                    VStack(alignment: .leading, spacing: 8) {
                        PageTitle("Starred")
                        Text(summary).font(.geistMono(12)).foregroundStyle(.ink2)
                    }
                    Spacer()
                    PlayShuffleButtons(tracks: library.starredSongs)
                }
                .padding(.horizontal, 24)
                if !library.starredAlbums.isEmpty { AlbumShelf(albums: library.starredAlbums) }
                if !library.starredSongs.isEmpty {
                    SongsSection(tracks: library.starredSongs,
                                 columns: [.title, .artist, .album, .genre, .quality, .time],
                                 autosaveKey: "starred", remembersScroll: true)
                }
            }
            .padding(.vertical, 24)
        }
    }

    private var summary: String {
        [library.starredAlbums.isEmpty ? nil : albumCount(library.starredAlbums.count),
         library.starredSongs.isEmpty ? nil : trackSummary(library.starredSongs)]
            .compactMap(\.self).joined(separator: " · ")
    }
}
