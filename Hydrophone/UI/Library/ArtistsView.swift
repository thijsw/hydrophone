import SwiftUI

/// Artists as a list with the selected one's page beside it. Which one that is
/// belongs to the `Navigator`, so back and forward know it.
struct ArtistsView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryModel.self) private var library
    @Environment(Navigator.self) private var navigator
    /// Too narrow for names beside the page: portraits only.
    @State private var isCompact = false

    private var selected: Artist? {
        func listed(_ id: Artist.ID?) -> Artist? { library.artists.first { $0.id == id } }
        // Someone who only appears on tracks isn't in the list, but has a page.
        if let artist = navigator.place.artist { return listed(artist.id) ?? artist }
        return listed(navigator.lastArtistID) ?? library.artists.first
    }

    var body: some View {
        HStack(spacing: 0) {
            list.frame(width: isCompact ? 72 : 232)
            Rectangle().fill(.hairline).frame(width: 1)
            if let artist = selected {
                // A new page per artist, rather than the last one's albums
                // under the next one's name.
                ArtistDetailView(artist: artist).id(artist.id)
            } else {
                placeholder.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 640 } action: { isCompact = $0 }
        .navigationTitle("Artists")
    }

    @ViewBuilder private var placeholder: some View {
        switch library.artistsState {
        case .idle, .loading: ProgressView()
        case .loaded: ContentUnavailableView("No Artists", systemImage: "music.mic")
        case let .failed(message):
            LoadFailedView(title: "Can’t Load Artists", message: message) {
                Task { await library.loadArtistsIfNeeded() }
            }
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List(selection: Binding(
                get: { selected?.id },
                set: { id in
                    if let artist = library.artists.first(where: { $0.id == id }) { navigator.showArtist(artist) }
                }
            )) {
                ForEach(library.artists) { artist in
                    row(artist)
                        .tag(artist.id)
                        .listRowSeparator(.hidden)
                        .listRowBackground(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(artist.id == selected?.id ? .selected : .clear)
                                .padding(.horizontal, 8))
                        .contextMenu {
                            Button("Start Artist Radio") { app.startRadio(from: artist) }
                                .disabled(app.isPreparingMix)
                        }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(ListSelectionHighlightDisabler())
            // Opened from elsewhere: bring the artist into view.
            .task(id: "\(library.artists.count)-\(navigator.place.artist?.id ?? "")") {
                if let id = selected?.id { proxy.scrollTo(id) }
            }
        }
    }

    private func row(_ artist: Artist) -> some View {
        HStack(spacing: 10) {
            ArtworkView(coverArt: artist.coverArt, size: 36, cornerRadius: 18, title: artist.name)
            if !isCompact {
                Text(artist.name).font(.geist(13)).foregroundStyle(.ink).lineLimit(1)
                Spacer(minLength: 4)
                if let count = artist.albumCount {
                    Text("\(count)").font(.geistMono(11)).foregroundStyle(.ink3)
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 2)
        .help(isCompact ? artist.name : "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(artist.name)
    }
}

/// An artist's page: portrait and bio, their most popular songs, their albums
/// and similar artists.
struct ArtistDetailView: View {
    let artist: Artist
    @Environment(AppModel.self) private var app
    @Environment(LibraryModel.self) private var library
    @State private var albumsState: LibraryModel.Load<[Album]> = .loading
    /// Bumped to load again.
    @State private var attempt = 0
    @State private var topSongs: [Song] = []
    @State private var info: ArtistInfo?
    /// Persisted (not @State) as the id of the artist whose bio is expanded:
    /// opening an album tears this view down, and Back must not collapse the
    /// bio. A different artist naturally reads as collapsed.
    @AppStorage("artistBioExpandedID") private var bioExpandedID = ""

    private var albums: [Album] {
        if case let .loaded(albums) = albumsState { return albums }
        return []
    }

    private var bioExpanded: Bool { bioExpandedID == artist.id }

    /// Per-artist scroll memory (see `Binding.scrollMemory`): scoped by
    /// artist id so only Back-from-an-album restores; the first album is the
    /// top id.
    @AppStorage("artistDetailScroll") private var storedScroll = ""
    /// The restore has been consumed by a user scroll (see `scrollMemory`).
    @State private var scrollRestored = false

    private var scrollBinding: Binding<Album.ID?> {
        .scrollMemory(read: { storedScroll }, write: { storedScroll = $0 },
                      consumed: $scrollRestored, scope: artist.id,
                      topIDs: { Set(albums.prefix(1).map(\.id)) })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                header.padding(.horizontal, 24)
                if !topSongs.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle("Top Songs").padding(.horizontal, 24)
                        TrackTableView(tracks: topSongs, columns: [.title, .album, .plays, .time], fitsContent: true)
                    }
                }
                albumsSection
                if let similar = info?.similarArtist, !similar.isEmpty {
                    Shelf(title: "Similar Artists") {
                        ForEach(similar) { ArtistTile(artist: $0) }
                    }
                }
            }
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollPosition(id: scrollBinding, anchor: .top)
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

    @ViewBuilder private var albumsSection: some View {
        switch albumsState {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
        case let .loaded(albums) where !albums.isEmpty:
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle("Albums")
                AlignedAdaptiveGrid(tileMinimum: 148, spacing: 20) { _ in
                    ForEach(albums) { AlbumTile(album: $0, subtitle: $0.year.map(String.init)) }
                }
            }
            .padding(.horizontal, 24)
        case .loaded: EmptyView()
        case let .failed(message):
            LoadFailedView(title: "Can’t Load Albums", message: message) {
                albumsState = .loading
                attempt += 1
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 24) {
                    portrait
                    titleAndButtons
                }
                VStack(alignment: .leading, spacing: 16) {
                    portrait
                    titleAndButtons
                }
            }
            bio
        }
    }

    private var portrait: some View {
        ArtworkView(coverArt: artist.coverArt, size: 128, cornerRadius: 64, title: artist.name)
    }

    private var titleAndButtons: some View {
        VStack(alignment: .leading, spacing: 10) {
            PageTitle(artist.name)
            if !albums.isEmpty { Text(albumSummary).font(.geistMono(12)).foregroundStyle(.ink2) }
            HStack(spacing: 8) {
                Button("Play") { app.play(albums: albums) }
                    .buttonStyle(PillButtonStyle(kind: .filled))
                    .disabled(albums.isEmpty)
                Button("Shuffle") { app.play(albums: albums, shuffled: true) }
                    .disabled(albums.isEmpty)
                Button("Radio") { app.startRadio(from: artist) }
                    .help("Play a mix of this artist and similar music")
            }
            .buttonStyle(PillButtonStyle())
            .disabled(app.isPreparingMix)
        }
    }

    private var albumSummary: String {
        let songs = albums.reduce(0) { $0 + ($1.songCount ?? 0) }
        return "\(albums.count) album\(albums.count == 1 ? "" : "s") · \(songs) song\(songs == 1 ? "" : "s")"
    }

    @ViewBuilder private var bio: some View {
        if let text = info?.plainBiography {
            Button {
                withAnimation { bioExpandedID = bioExpanded ? "" : artist.id }
            } label: {
                Text(text)
                    .font(.geist(13)).lineSpacing(3).foregroundStyle(.ink2)
                    .lineLimit(bioExpanded ? nil : 3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: 680, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(bioExpanded ? "Show less" : "Read the full biography")
        }
    }
}
