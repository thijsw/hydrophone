import SwiftUI

/// An artist's portrait and biography, most popular songs, albums, and artists
/// like them.
struct ArtistView: View {
    let artist: Artist
    @Environment(LibraryModel.self) private var library
    @Environment(MixModel.self) private var mixes
    @State private var albumsState: LibraryModel.Load<[Album]> = .loading
    @State private var topSongs: [Song] = []
    @State private var info: ArtistInfo?
    @State private var isBioExpanded = false
    /// Bumped to load again.
    @State private var attempt = 0

    private var albums: [Album] {
        if case let .loaded(albums) = albumsState { albums } else { [] }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                heading
                if !topSongs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        SectionTitle("Top Songs")
                        SongList(songs: topSongs, subtitle: \.album, detail: { $0.playCount.map(playCount) })
                    }
                }
                albumsSection
                if let similar = info?.similarArtist, !similar.isEmpty {
                    Shelf(title: "Similar Artists") {
                        ForEach(similar) { ArtistTile(artist: $0) }
                    }
                }
            }
            .pageMargins().padding(.top, 4).padding(.bottom, 24)
        }
        .background(.page)
        .navigationTitle(artist.name)
        .navigationBarTitleDisplayMode(.inline)
        // The page says it already.
        .toolbar { ToolbarItem(placement: .principal) { Text("") } }
        .task(id: attempt) {
            async let infoLoad = library.artistInfo(id: artist.id)
            async let topLoad = library.topSongs(artist: artist.name, count: 5)
            // Each as it arrives: the biography can take the server a while.
            do throws(SubsonicError) {
                albumsState = .loaded(try await library.albums(forArtist: artist.id))
            } catch {
                albumsState = .failed(error.userMessage)
            }
            topSongs = await topLoad
            info = await infoLoad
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
                    if !albums.isEmpty {
                        let songs = albums.reduce(0) { $0 + ($1.songCount ?? 0) }
                        Text("\(albumCount(albums.count)) · \(songCount(songs))")
                            .font(.geistMono(13)).foregroundStyle(.ink2)
                    }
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
            if let bio = info?.plainBiography {
                Button { withAnimation { isBioExpanded.toggle() } } label: {
                    Text(bio).font(.geist(15)).lineSpacing(3).foregroundStyle(.ink2)
                        .lineLimit(isBioExpanded ? nil : 3)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var albumsSection: some View {
        switch albumsState {
        case .idle, .loading: ProgressView().frame(maxWidth: .infinity)
        case let .failed(message):
            LoadFailedView(title: "Can’t Load Albums", message: message) {
                albumsState = .loading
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
