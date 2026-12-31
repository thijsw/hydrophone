import SwiftUI

/// Grid of album artwork with infinite-scroll pagination. Selecting an album
/// opens its track list.
struct AlbumsView: View {
    @Environment(MixModel.self) private var mixes
    @Environment(LibraryModel.self) private var library

    private static let scrollKey = "albumsScrollID"
    /// The restore has been consumed by a user scroll (see `scrollMemory`).
    @State private var scrollRestored = false

    /// Tracks the top-visible album id (see `Binding.scrollMemory`); cleared
    /// on filter/sort changes (a new ordering starts at the top). A saved id
    /// missing after relaunch (deep pagination) is a harmless no-op.
    private var scrollBinding: Binding<Album.ID?> {
        .scrollMemory(key: Self.scrollKey, consumed: $scrollRestored)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                AlbumFilterMenu()
                AlbumSortMenu(label: "Sort")
                Spacer()
                Button("Shuffle", systemImage: "shuffle") { mixes.shuffleAlbums() }
                    .disabled(mixes.isPreparing)
                    .help("Play random albums in full (uses the active filter)")
            }
            .buttonStyle(PillButtonStyle())
            .padding(.horizontal, 20)
            .frame(height: 48)

            ScrollView {
                AlignedAdaptiveGrid(tileMinimum: 160, spacing: 20) { _ in
                    ForEach(library.albums) { album in
                        AlbumTile(album: album, subtitle: album.artist ?? "—")
                            .task {
                                if album.id == library.albums.last?.id {
                                    await library.loadMoreAlbums()
                                }
                            }
                    }
                }
                .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)

                switch library.albumsState {
                case .idle, .loaded: EmptyView()
                case .loading: LoadingIndicator().padding()
                case let .failed(message):
                    LoadFailedView(title: "Can’t Load Albums", message: message) {
                        Task { await library.loadMoreAlbums() }
                    }
                }
            }
            .scrollPosition(id: scrollBinding, anchor: .top)
        }
        .navigationTitle("Albums")
        .onChange(of: library.albumFilter) { UserDefaults.standard.removeObject(forKey: Self.scrollKey) }
        .onChange(of: library.albumSortType) { UserDefaults.standard.removeObject(forKey: Self.scrollKey) }
        .task(id: library.catalog) {
            await library.loadAlbumsIfNeeded()
            await library.loadGenresIfNeeded()   // feeds the filter menu
        }
    }
}
