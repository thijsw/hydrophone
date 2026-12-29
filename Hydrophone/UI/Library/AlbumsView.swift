import SwiftUI

/// Grid of album artwork with infinite-scroll pagination. Selecting an album
/// opens its track list.
struct AlbumsView: View {
    @Environment(AppModel.self) private var app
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
                filterMenu
                sortMenu
                    // Genre/year are list *types* server-side, so an active
                    // filter owns the ordering.
                    .disabled(library.albumFilter != .none)
                Spacer()
                Button("Shuffle", systemImage: "shuffle") { app.shuffleAlbums() }
                    .disabled(app.isPreparingMix)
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
                case .loading: ProgressView().padding()
                case let .failed(message):
                    LoadFailedView(title: "Can’t Load Albums", message: message) {
                        Task { await library.loadMoreAlbums() }
                    }
                }
            }
            .scrollPosition(id: scrollBinding, anchor: .top)
        }
        .navigationTitle("Albums")
        .task {
            await library.loadAlbumsIfNeeded()
            await library.loadGenresIfNeeded()   // feeds the filter menu
        }
    }

    private var filterMenu: some View {
        Menu {
            Button("All Albums") {
                Task { await library.changeAlbumFilter(to: .none) }
            }
            Picker("Genre", selection: filterBinding) {
                ForEach(library.genres) { genre in
                    Text(genre.value).tag(LibraryModel.AlbumFilter.genre(genre.value))
                }
            }
            .pickerStyle(.menu)
            Picker("Decade", selection: filterBinding) {
                ForEach(Array(stride(from: 2020, through: 1950, by: -10)), id: \.self) { decade in
                    Text(verbatim: "\(decade)s")
                        .tag(LibraryModel.AlbumFilter.years(from: decade, through: decade + 9))
                }
            }
            .pickerStyle(.menu)
        } label: {
            PillMenuLabel(filterLabel)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PillButtonStyle(kind: library.albumFilter == .none ? .outlined : .filled))
        .fixedSize()
        .help("Filter Albums")
    }

    private var filterBinding: Binding<LibraryModel.AlbumFilter> {
        Binding(
            get: { library.albumFilter },
            set: { filter in
                UserDefaults.standard.removeObject(forKey: Self.scrollKey)
                Task { await library.changeAlbumFilter(to: filter) }
            }
        )
    }

    private var filterLabel: String {
        switch library.albumFilter {
        case .none: return "Filter"
        case let .genre(name): return name
        case let .years(from, _): return "\(from)s"
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort By", selection: Binding(
                get: { library.albumSortType },
                set: { type in
                    UserDefaults.standard.removeObject(forKey: Self.scrollKey)
                    Task { await library.changeAlbumSort(to: type) }
                }
            )) {
                Text("Recently Added").tag("newest")
                Text("Recently Played").tag("recent")
                Text("Most Played").tag("frequent")
                Text("Title").tag("alphabeticalByName")
                Text("Artist").tag("alphabeticalByArtist")
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            PillMenuLabel("Sort")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort Albums")
    }
}
