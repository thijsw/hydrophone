import SwiftUI

/// An album's cover, songs and the artist's other albums, on the cover's color.
struct AlbumView: View {
    let album: Album
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    @State private var detail: LibraryModel.Load<Album> = .loading
    @State private var otherAlbums: [Album] = []
    @State private var tint: Color?
    /// The name has scrolled away, so the bar shows it.
    @State private var isTitleHidden = false
    @State private var isAddingPlaylist = false

    private var songs: [Song] {
        if case let .loaded(album) = detail { album.song ?? [] } else { [] }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ArtworkView(coverArt: album.coverArt, cacheKey: album.artworkKey, size: 232, cornerRadius: 12,
                            title: album.name)
                    .shadow(color: .black.opacity(0.35), radius: 20, y: 12)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4).padding(.bottom, 20)
                heading
                HStack(spacing: 10) { PlayShuffleButtons(tracks: songs, isWide: true) }
                    .padding(.top, 18).padding(.bottom, 10)
                songList
                if !otherAlbums.isEmpty { moreByArtist }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
            .background(alignment: .top) { glow }
        }
        .background(.page)
        .navigationTitle(isTitleHidden ? album.name : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .newPlaylistPrompt(isPresented: $isAddingPlaylist, songs: songs)
        .task {
            let color = await ArtworkCache.shared.tint(of: album)
            withAnimation { tint = color.map { Color(platform: $0) } }
        }
        .task { await load() }
        .task {
            guard let artist = album.artistId else { return }
            otherAlbums = ((try? await library.albums(forArtist: artist)) ?? []).filter { $0.id != album.id }
        }
        .task { await library.loadStarredIfNeeded() }
    }

    private func load() async {
        detail = .loading
        let loaded = await library.album(id: album.id)
        if Task.isCancelled { return }
        detail = loaded.map { .loaded($0) } ?? .failed("The server didn’t send its songs.")
    }

    /// The cover's color, scrolling along with it. It starts far above the page,
    /// for when that is pulled down.
    @ViewBuilder private var glow: some View {
        if let tint {
            VStack(spacing: 0) {
                tint.frame(height: 600)
                LinearGradient(colors: [tint, .clear], startPoint: .top, endPoint: .bottom).frame(height: 460)
            }
            .opacity(colorScheme == .dark ? 0.7 : 0.45)
            .offset(y: -700)
        }
    }

    // MARK: - Heading

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(album.name)
                .font(.geist(34, .medium)).kerning(-0.7)
                .foregroundStyle(.ink)
                .accessibilityAddTraits(.isHeader)
                .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).maxY < 0 } action: { isTitleHidden = $0 }
            Text(album.artist ?? "—").font(.geist(17, .medium)).foregroundStyle(.ink)
            HStack(spacing: 8) {
                Text(facts).font(.geistMono(13)).foregroundStyle(.ink2)
                QualityBadges(tracks: songs).fixedSize()
            }
            .lineLimit(1)
            .frame(minHeight: 20)
        }
    }

    /// "2024 · Electronic · 33:28"
    private var facts: String {
        let total = songs.reduce(0) { $0 + ($1.duration ?? 0) }
        return [album.year.map(String.init), album.displayGenre, total > 0 ? formatTime(total) : nil]
            .compactMap(\.self).joined(separator: " · ")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            let isStarred = library.isStarred(album: album)
            Button(isStarred ? "Unstar" : "Star", systemImage: isStarred ? "star.fill" : "star") {
                Task { await library.setAlbumStarred(!isStarred, albumId: album.id) }
            }
            Menu("More", systemImage: "ellipsis") {
                QueueMenuItems(songs: songs)
                AddToPlaylistMenu(songs: songs, isAddingPlaylist: $isAddingPlaylist)
            }
            .disabled(songs.isEmpty)
        }
    }

    // MARK: - Songs

    @ViewBuilder private var songList: some View {
        switch detail {
        case .idle, .loading: ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
        case let .failed(message):
            LoadFailedView(title: "Can’t Load Album", message: message) { Task { await load() } }
        case let .loaded(loaded):
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(TrackTableRow.build(tracks: songs, headers: loaded.discSubtitles), id: \.self) { row in
                    switch row {
                    case let .header(disc): discHeader(disc)
                    case let .track(index): songRow(index)
                    }
                }
            }
        }
    }

    private func discHeader(_ header: DiscHeader) -> some View {
        HStack(spacing: 8) {
            Text("Disc \(header.disc)").font(.geist(16, .medium)).foregroundStyle(.ink)
            Text(header.subtitle ?? "").font(.geist(16)).foregroundStyle(.ink2).lineLimit(1)
        }
        .frame(minHeight: 60, alignment: .bottom)
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func songRow(_ index: Int) -> some View {
        let song = songs[index]
        return SongRow(song: song, artist: song.artist == album.artist ? nil : song.artist) {
            Text(song.track.map(String.init) ?? "").font(.geistMono(14)).foregroundStyle(.ink3)
        } play: {
            player.play(tracks: songs, startAt: index)
        }
    }

    private var moreByArtist: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle("More by \(album.artist ?? "this artist")")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(otherAlbums) { other in
                        AlbumTile(album: other, subtitle: other.year.map(String.init)).frame(width: 140)
                    }
                }
            }
            .scrollClipDisabled()
        }
        .padding(.top, 28)
    }
}
