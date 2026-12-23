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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                TrackTableView(tracks: tracks, columns: columns, sortAutosaveKey: "album",
                               discHeaders: discSubtitles, fitsContent: true)
                if !otherAlbums.isEmpty { moreByArtist }
            }
        }
        .navigationTitle(album.name)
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
        CollectionHeader(coverArt: album.coverArt, cacheKey: album.artworkKey, title: album.name, tracks: tracks) {
            details
        } actions: {
            // The library owns star state, optimistic overrides included:
            // every star reads the same `isStarred`.
            let isStarred = library.isStarred(album: album)
            StarButton(isStarred: isStarred) {
                Task { await library.setAlbumStarred(!isStarred, albumId: album.id) }
            }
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

    // MARK: - More by the artist

    private func moreAlbums() async -> [Album] {
        guard let artistId = album.artistId else { return [] }
        return ((try? await library.albums(forArtist: artistId)) ?? []).filter { $0.id != album.id }
    }

    private var moreByArtist: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("More by \(album.artist ?? "this artist")")
            AlignedAdaptiveGrid(tileMinimum: 132, spacing: 20) { _ in
                ForEach(otherAlbums) { other in
                    AlbumTile(album: other, subtitle: other.year.map(String.init))
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 32).padding(.bottom, 24)
    }
}
