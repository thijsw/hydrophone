import QuickLook
import SwiftUI

/// An album over its section (`Navigator`): a large header, every track, and
/// the artist's other albums, scrolling as one page.
struct AlbumDetailView: View {
    let album: Album
    @Environment(LibraryModel.self) private var library
    @Environment(Navigator.self) private var navigator
    @State private var tracks: [Song] = []
    @State private var discSubtitles: [Int: String] = [:]
    @State private var otherAlbums: [Album] = []
    /// Full-resolution cover staged for Quick Look.
    @State private var coverPreview: URL?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 20)
                TrackTableView(tracks: tracks, columns: columns, sortAutosaveKey: "album",
                               discHeaders: discSubtitles, fitsContent: true)
                if !otherAlbums.isEmpty { moreByArtist }
            }
        }
        .navigationTitle(album.name)
        .quickLookPreview($coverPreview)
        .task(id: album.id) {
            (tracks, discSubtitles, otherAlbums) = ([], [:], [])
            async let others = moreAlbums()
            // One getAlbum fetch supplies both the tracks and the disc
            // subtitles (multi-disc headers). A cancelled fetch (album
            // switched underneath) resolves nil — don't clobber with empty.
            let detail = await library.album(id: album.id)
            if Task.isCancelled { return }
            tracks = detail?.song ?? []
            discSubtitles = detail?.discSubtitles ?? [:]
            let loaded = await others
            if Task.isCancelled { return }
            otherAlbums = loaded
            await library.loadStarredIfNeeded()
        }
    }

    /// The artist only gets a column where it differs: on compilations.
    private var columns: [TrackColumn] {
        let isCompilation = tracks.contains { $0.artist != album.artist }
        return isCompilation ? [.number, .title, .artist, .plays, .time] : [.number, .title, .plays, .time]
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .bottom, spacing: 24) {
            Button(action: previewCover) {
                ArtworkView(coverArt: album.coverArt, cacheKey: album.artworkKey,
                            size: 176, cornerRadius: 8, title: album.name)
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
            }
            .buttonStyle(.plain)
            .help("Show full-size artwork")
            .accessibilityLabel("Show full-size artwork")

            VStack(alignment: .leading, spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    Text(album.name).font(.geist(44, .medium)).kerning(-1.1).lineLimit(1)
                    Text(album.name).font(.geist(28, .medium)).kerning(-0.5).lineLimit(3)
                }
                .foregroundStyle(.ink)
                .textSelection(.enabled)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        details
                        if !tracks.isEmpty { Text("·") }
                        summary
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) { details }
                        summary
                    }
                }
                .font(.geist(14))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                HStack(spacing: 6) {
                    if let format = shared(\.qualityLabel) { Badge(text: format) }
                    if let resolution = shared(\.resolutionLabel) {
                        Badge(text: resolution, isHiRes: tracks.contains(where: \.isHiRes))
                    }
                }
                HStack(spacing: 8) {
                    PlayShuffleButtons(tracks: tracks)
                    // The library owns star state, optimistic overrides
                    // included: every star reads the same `isStarred`.
                    let isStarred = library.isStarred(album: album)
                    StarButton(isStarred: isStarred) {
                        Task { await library.setAlbumStarred(!isStarred, albumId: album.id) }
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var details: some View {
        Group {
            if let artistId = album.artistId, let name = album.artist {
                Button(name) { navigator.openArtist(Artist(id: artistId, name: name)) }
                    .buttonStyle(.plain)
                    .help("Go to Artist")
            } else {
                Text(album.artist ?? "—")
            }
        }
        .font(.geist(14, .medium)).foregroundStyle(.ink)
        ForEach([album.year.map(String.init), album.displayGenre].compactMap(\.self), id: \.self) {
            Text("· \($0)")
        }
    }

    @ViewBuilder private var summary: some View {
        if !tracks.isEmpty { Text(trackSummary(tracks)).font(.geistMono(12)) }
    }

    /// A label all tracks have in common (nil for a mix).
    private func shared(_ label: (Song) -> String?) -> String? {
        let labels = Set(tracks.map(label))
        return labels.count == 1 ? labels.first ?? nil : nil
    }

    private func previewCover() {
        Task {
            coverPreview = await ArtworkCache.shared.originalImageFileURL(
                coverArt: album.coverArt, cacheKey: album.artworkKey, displayName: album.name)
        }
    }

    // MARK: - More by the artist

    private func moreAlbums() async -> [Album] {
        guard let artistId = album.artistId else { return [] }
        return await library.albums(forArtist: artistId).filter { $0.id != album.id }
    }

    private var moreByArtist: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("More by \(album.artist ?? "this artist")")
                .font(.geist(18, .medium)).kerning(-0.2).foregroundStyle(.ink)
            AlignedAdaptiveGrid(tileMinimum: 132, spacing: 20) {
                ForEach(otherAlbums) { other in
                    Button { navigator.openAlbum(other) } label: {
                        AlbumGridCell(coverArt: other.coverArt, cacheKey: other.artworkKey,
                                      title: other.name, subtitle: other.year.map(String.init))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 24)
    }
}
