import SwiftUI

/// All albums, two next to each other. More load near the end.
struct AlbumsView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(MixModel.self) private var mixes

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack(spacing: 8) {
                    AlbumFilterMenu()
                    AlbumSortMenu()
                    Spacer(minLength: 0)
                    Button("Shuffle", systemImage: "shuffle") { mixes.shuffleAlbums() }
                        .buttonStyle(PillButtonStyle())
                        .disabled(mixes.isPreparing)
                }
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                    ForEach(library.albums) { album in
                        AlbumTile(album: album, subtitle: album.artist ?? "—").task {
                            if album.id == library.albums.last?.id { await library.loadMoreAlbums() }
                        }
                    }
                }
                switch library.albumsState {
                case .idle, .loaded: EmptyView()
                case .loading: LoadingIndicator()
                case let .failed(message):
                    LoadFailedView(title: "Can’t Load Albums", message: message) {
                        Task { await library.loadMoreAlbums() }
                    }
                }
            }
            .pageMargins().padding(.vertical, 8)
        }
        .background(.page)
        .navigationTitle("Albums")
        .task(id: library.catalog) {
            await library.loadAlbumsIfNeeded()
            await library.loadGenresIfNeeded()   // feeds the filter menu
        }
    }
}
