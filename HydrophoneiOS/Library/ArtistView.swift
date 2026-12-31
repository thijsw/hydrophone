import SwiftUI

/// An artist's portrait and biography, most popular songs, albums, and artists
/// like them.
struct ArtistView: View {
    let artist: Artist
    @Environment(LibraryModel.self) private var library
    @Environment(MixModel.self) private var mixes
    @State private var page = ArtistPage()
    @State private var isBioExpanded = false
    /// Bumped to load again.
    @State private var attempt = 0

    private var albums: [Album] { page.albums }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                heading
                VStack(alignment: .leading, spacing: 28) {
                    bio
                    if page.areTopSongsSettled {
                        music
                    } else {
                        LoadingIndicator().frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, hasBio ? 0 : 10)
                .appears(when: page.isComplete)
            }
            .pageMargins().padding(.top, 4).padding(.bottom, 24)
        }
        .background(.page)
        .navigationTitle(artist.name)
        .navigationBarTitleDisplayMode(.inline)
        // The page says it already.
        .toolbar { ToolbarItem(placement: .principal) { Text("") } }
        .task(id: attempt) {
            await page.load(artist, from: library)
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 18) {
                ArtworkView(coverArt: artist.coverArt ?? albums.first?.coverArt, size: 112, cornerRadius: 56,
                            title: artist.name)
                VStack(alignment: .leading, spacing: 4) {
                    Text(artist.name).font(.geist(32, .medium)).kerning(-0.6).foregroundStyle(.ink)
                        .lineLimit(3).minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                    Text(page.summary).font(.geistMono(13)).foregroundStyle(.ink2)
                        .opacity(albums.isEmpty ? 0 : 1)
                }
            }
            HStack(spacing: 8) {
                Button("Play", systemImage: "play.fill") { mixes.play(albums: albums) }
                    .buttonStyle(PillButtonStyle(kind: .filled, isWide: true))
                    .disabled(albums.isEmpty)
                Button("Shuffle", systemImage: "shuffle") { mixes.play(albums: albums, shuffled: true) }
                    .disabled(albums.isEmpty)
                Button("Radio", systemImage: "dot.radiowaves.left.and.right") { mixes.startRadio(from: artist) }
            }
            .buttonStyle(PillButtonStyle(isWide: true))
            .disabled(mixes.isPreparing)
            .lineLimit(1)
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
    }

    /// Or room for one that's still to come.
    private var hasBio: Bool { !page.isInfoLoaded || page.info?.plainBiography != nil }

    @ViewBuilder private var bio: some View {
        if let text = page.info?.plainBiography {
            Button { withAnimation { isBioExpanded.toggle() } } label: {
                Text(text).font(.geist(15)).lineSpacing(3).foregroundStyle(.ink2)
                    .lineLimit(isBioExpanded ? nil : 3)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)
        } else if !page.isInfoLoaded {
            // Room for what's likely to come.
            Text(" \n \n ").font(.geist(15)).lineSpacing(3).hidden()
        }
    }

    @ViewBuilder private var music: some View {
        if !page.topSongs.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle("Top Songs")
                SongList(songs: page.topSongs, subtitle: \.album, detail: { $0.playCount.map(playCount) })
            }
        }
        albumsSection
        if !page.albumsState.isLoading, let similar = page.info?.similarArtist, !similar.isEmpty {
            Shelf(title: "Similar Artists") {
                ForEach(similar) { ArtistTile(artist: $0) }
            }
        }
    }

    @ViewBuilder private var albumsSection: some View {
        switch page.albumsState {
        case .idle, .loading: LoadingIndicator().frame(maxWidth: .infinity)
        case let .failed(message):
            LoadFailedView(title: "Can’t Load Albums", message: message) {
                attempt += 1
            }
        case let .loaded(albums) where !albums.isEmpty:
            Shelf(title: "Albums") {
                ForEach(albums) { AlbumTile(album: $0, subtitle: $0.year.map(String.init)).frame(width: 173) }
            }
        case .loaded: EmptyView()
        }
    }
}
