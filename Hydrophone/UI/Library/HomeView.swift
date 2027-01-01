import SwiftUI

/// The Home page: a greeting with a way back into the music, then albums to
/// go on with, each group in its own form. Backed by the server's
/// `getAlbumList2` list types; recently and most played are fed by the app's
/// own scrobbling.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryModel.self) private var library
    @Environment(Navigator.self) private var navigator
    @Environment(\.scenePhase) private var scenePhase

    /// The restore has been consumed by a user scroll (see `scrollMemory`).
    @State private var scrollRestored = false

    /// Section-level scroll memory (see `Binding.scrollMemory`) — the
    /// shelves are the scroll targets; the greeting is the top id.
    private var scrollBinding: Binding<String?> {
        .scrollMemory(key: "homeScrollID", consumed: $scrollRestored, topIDs: { ["greeting"] })
    }

    private var allEmpty: Bool {
        library.homeNewest.isEmpty && library.homeRecent.isEmpty
            && library.homeFrequent.isEmpty && library.homeRandom.isEmpty
    }

    var body: some View {
        Group {
            if allEmpty {
                switch library.homeState {
                case .idle, .loading: LoadingIndicator()
                case .loaded:
                    ContentUnavailableView("Nothing Here Yet", systemImage: "house",
                                           description: Text("Albums appear here as your library grows."))
                case let .failed(message):
                    LoadFailedView(title: "Can’t Load Home", message: message) {
                        Task { await library.reloadHome() }
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(HomeResumeCard.greeting())
                                .font(.geist(28, .medium)).kerning(-0.5).foregroundStyle(.ink)
                            HomeResumeCard(openCurrent: app.showCurrentAlbum,
                                           openAlbum: navigator.openAlbum)
                        }
                        .padding(.horizontal, 24)
                        .id("greeting")

                        if !library.homeRecent.isEmpty {
                            AlbumShelf(title: "Keep Listening", albums: library.homeRecent)
                                .id("keepListening")
                        }
                        if !library.homeNewest.isEmpty { recentlyAdded.id("recentlyAdded") }
                        if !library.homeFrequent.isEmpty { mostPlayed.id("mostPlayed") }
                        if !library.homeRandom.isEmpty {
                            AlbumShelf(title: "Something Else", albums: library.homeRandom) { rerollButton }
                                .id("random")
                        }
                    }
                    .padding(.vertical, 24)
                    .scrollTargetLayout()
                }
                .scrollPosition(id: scrollBinding, anchor: .top)
            }
        }
        .navigationTitle("Home")
        .task { await library.loadHomeIfNeeded() }
        // Back after a while: there may be something new.
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await library.loadHomeIfNeeded() } }
        }
    }

    private var recentlyAdded: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Recently Added")
            AlignedAdaptiveGrid(tileMinimum: 148, spacing: 20) { columns in
                ForEach(library.homeNewest.prefix(columns * 2)) {
                    AlbumTile(album: $0, subtitle: $0.artist ?? "—")
                }
            }
        }
        .padding(.horizontal, 24)
    }

    private var mostPlayed: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Most Played").padding(.horizontal, 8)
            ForEach(library.homeFrequent.prefix(6)) { HomeAlbumRow(album: $0) }
        }
        .padding(.horizontal, 16)
    }

    private var rerollButton: some View {
        Button { Task { await library.rerollRandomAlbums() } } label: {
            Label("New Random Picks", systemImage: "arrow.clockwise")
        }
        .buttonStyle(IconButtonStyle())
        .help("New Random Picks")
    }
}

/// One of the most played albums, with how often.
private struct HomeAlbumRow: View {
    let album: Album
    @Environment(Navigator.self) private var navigator
    @State private var hovering = false

    var body: some View {
        Button { navigator.openAlbum(album) } label: {
            HStack(spacing: 12) {
                ArtworkView(album: album, size: 36, cornerRadius: 4)
                Text(album.name).font(.geist(13, .medium)).foregroundStyle(.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(album.artist ?? "—").font(.geist(13)).foregroundStyle(.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let plays = album.playCount {
                    Text(playCount(plays))
                        .font(.geistMono(12)).foregroundStyle(.ink3)
                        .frame(width: 104, alignment: .trailing)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 48)
            .background(hovering ? .hover : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu { AlbumMenuItems(album: album, showArtist: navigator.openArtist) }
    }
}
