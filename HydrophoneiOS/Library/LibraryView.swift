import SwiftUI

/// Everything on the server by kind, and the playlists.
struct LibraryView: View {
    @Environment(LibraryModel.self) private var library
    @State private var isAddingPlaylist = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(LibrarySection.allCases, id: \.self) { section in
                    NavigationLink(value: section) { row(section) }
                    Hairline()
                }
                HStack {
                    SectionTitle("Playlists")
                    Spacer()
                    Button("New Playlist", systemImage: "plus") { isAddingPlaylist = true }
                        .buttonStyle(SymbolButtonStyle(size: 20, alignment: .trailing))
                        .foregroundStyle(.tint)
                }
                .padding(.top, 28)
                if library.arePlaylistsLoaded, library.playlists.isEmpty {
                    Text("No playlists").font(.geist(16)).foregroundStyle(.ink2).padding(.vertical, 12)
                }
                ForEach(library.playlists) { playlist in
                    NavigationLink(value: playlist) { row(playlist) }
                }
            }
            .buttonStyle(.plain)
            .pageMargins().padding(.bottom, 24)
        }
        .background(.page)
        .navigationTitle("Library")
        .refreshable { await library.reloadPlaylists() }
        .newPlaylistPrompt(isPresented: $isAddingPlaylist)
        .task { await library.loadPlaylistsIfNeeded() }
    }

    private func row(_ section: LibrarySection) -> some View {
        HStack(spacing: 14) {
            Image(systemName: section.symbol).font(.system(size: 19)).foregroundStyle(.tint).frame(width: 26)
            Text(section.title).font(.geist(18)).foregroundStyle(.ink)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .medium)).foregroundStyle(.ink3)
        }
        .frame(minHeight: 52)
        .contentShape(.rect)
    }

    private func row(_ playlist: Playlist) -> some View {
        HStack(spacing: 14) {
            ArtworkView(coverArt: playlist.coverArt, size: 52, title: playlist.name)
            VStack(alignment: .leading, spacing: 2) {
                Text(playlist.name).font(.geist(16)).foregroundStyle(.ink)
                Text(songCount(playlist.songCount ?? 0)).font(.geist(13)).foregroundStyle(.ink2)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .frame(minHeight: 68)
        .contentShape(.rect)
    }
}

enum LibrarySection: CaseIterable {
    case albums, artists, songs, starred

    var title: String {
        switch self {
        case .albums: "Albums"
        case .artists: "Artists"
        case .songs: "Songs"
        case .starred: "Starred"
        }
    }

    var symbol: String {
        switch self {
        case .albums: "square.stack"
        case .artists: "music.mic"
        case .songs: "music.note"
        case .starred: "star"
        }
    }
}
