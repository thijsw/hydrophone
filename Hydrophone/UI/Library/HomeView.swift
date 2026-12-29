import SwiftUI

/// The Home page: a greeting with a way back into the music, then albums to
/// go on with, each group in its own form. Backed by the server's
/// `getAlbumList2` list types; recently and most played are fed by the app's
/// own scrobbling.
struct HomeView: View {
    @Environment(LibraryModel.self) private var library

    /// Section-level scroll memory (see `Binding.scrollMemory`) — the
    /// shelves are the scroll targets; the greeting is the top id.
    @AppStorage("homeScrollID") private var storedScrollID = ""
    /// The restore has been consumed by a user scroll (see `scrollMemory`).
    @State private var scrollRestored = false

    private var scrollBinding: Binding<String?> {
        .scrollMemory(read: { storedScrollID }, write: { storedScrollID = $0 },
                      consumed: $scrollRestored, topIDs: { ["greeting"] })
    }

    private var allEmpty: Bool {
        library.homeNewest.isEmpty && library.homeRecent.isEmpty
            && library.homeFrequent.isEmpty && library.homeRandom.isEmpty
    }

    var body: some View {
        Group {
            if allEmpty {
                switch library.homeState {
                case .idle, .loading: ProgressView()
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
                            Text(greeting).font(.geist(28, .medium)).kerning(-0.5).foregroundStyle(.ink)
                            HomeResumeCard()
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
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good Morning"
        case 12..<18: "Good Afternoon"
        default: "Good Evening"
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

/// The way back into the music: the queue as it was left, or else the album
/// played last. Tinted by its cover.
private struct HomeResumeCard: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Navigator.self) private var navigator

    /// A restored queue that hasn't been started yet.
    private var waiting: Song? { player.state == .stopped ? player.currentTrack : nil }
    /// What's playing already needs no way back.
    private var recent: Album? { library.homeRecent.first { $0.id != player.currentTrack?.albumId } }

    var body: some View {
        if let song = waiting {
            HomeCard(coverArt: song.coverArt, cacheKey: song.artworkKey, cover: song.album ?? song.title,
                     eyebrow: "Pick up where you left off", title: song.title,
                     detail: [song.artist, queueDetail].compactMap(\.self).joined(separator: " · "),
                     action: "Resume", play: player.togglePlayPause, open: app.showCurrentAlbum)
        } else if let album = recent {
            HomeCard(coverArt: album.coverArt, cacheKey: album.artworkKey, cover: album.name,
                     eyebrow: "Jump back in", title: album.name, detail: album.artist ?? "—",
                     action: "Play", play: { app.play(albums: [album]) }, open: { navigator.openAlbum(album) })
                .disabled(app.isPreparingMix)
        }
    }

    private var queueDetail: String {
        let time = "\(formatTime(player.position)) of \(formatTime(player.duration))"
        return player.upNext.isEmpty ? time : "\(time), \(player.upNext.count) more in queue"
    }
}

private struct HomeCard: View {
    let coverArt: String?
    let cacheKey: String?
    /// Name on the cover, for when it's missing.
    let cover: String
    let eyebrow: String
    let title: String
    let detail: String
    let action: String
    let play: () -> Void
    let open: () -> Void
    @State private var tint: Color?

    var body: some View {
        HStack(spacing: 20) {
            Button(action: open) {
                ArtworkView(coverArt: coverArt, cacheKey: cacheKey, size: 112, cornerRadius: 8, title: cover)
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show Album")
            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(eyebrow)
                Text(title)
                    .font(.geist(24, .medium)).kerning(-0.4).foregroundStyle(.ink)
                    .lineLimit(2)
                Text(detail).font(.geist(13)).foregroundStyle(.ink2).lineLimit(2)
                Button(action, systemImage: "play.fill", action: play)
                    .buttonStyle(PillButtonStyle(kind: .filled))
                    .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 12).fill(.hover)
            if let tint {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [tint.opacity(0.4), tint.opacity(0.08)],
                                         startPoint: .leading, endPoint: .trailing))
            }
        }
        .task(id: cacheKey) {
            let color = await ArtworkCache.shared.image(coverArt: coverArt, cacheKey: cacheKey, size: 320)?
                .characteristicColor
            if !Task.isCancelled { tint = color.map { Color(nsColor: $0) } }
        }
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
                ArtworkView(coverArt: album.coverArt, cacheKey: album.artworkKey,
                            size: 36, cornerRadius: 4, title: album.name)
                Text(album.name).font(.geist(13, .medium)).foregroundStyle(.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(album.artist ?? "—").font(.geist(13)).foregroundStyle(.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let plays = album.playCount {
                    Text("\(plays.formatted()) play\(plays == 1 ? "" : "s")")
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
    }
}
