import SwiftUI

/// Everything on the server by kind, and the playlists.
struct LibraryView: View {
    @Environment(LibraryModel.self) private var library
    @State private var isAddingPlaylist = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(LibrarySection.allCases, id: \.self) { section in
                        NavigationLink(value: section) { row(section) }
                        Rectangle().fill(.hairline).frame(height: 1)
                    }
                    HStack {
                        SectionTitle("Playlists")
                        Spacer()
                        Button("New Playlist", systemImage: "plus") { isAddingPlaylist = true }
                            .labelStyle(.iconOnly)
                            .font(.system(size: 20))
                            .foregroundStyle(.tint)
                            .frame(width: 44, height: 44, alignment: .trailing)
                            .contentShape(.rect)
                    }
                    .padding(.top, 28)
                    ForEach(library.playlists) { playlist in
                        NavigationLink(value: playlist) { row(playlist) }
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(.page)
            .navigationTitle("Library")
            .navigationDestination(for: LibrarySection.self) { section in
                switch section {
                case .albums: AlbumsView()
                case .artists, .songs, .starred: UnbuiltView(title: section.title)
                }
            }
            .navigationDestination(for: Album.self) { AlbumView(album: $0) }
            .navigationDestination(for: Playlist.self) { UnbuiltView(title: $0.name) }
            .refreshable { await library.reloadPlaylists() }
        }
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

private enum LibrarySection: CaseIterable {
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
