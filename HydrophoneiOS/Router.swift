import SwiftUI

enum RootTab: CaseIterable {
    case home, library, search

    var title: String {
        switch self {
        case .home: "Home"
        case .library: "Library"
        case .search: "Search"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .library: "books.vertical"
        case .search: "magnifyingglass"
        }
    }
}

/// Where the app is: the tab, the pages opened on each, and the player over
/// them. Lets menus and the player open a page.
@MainActor
@Observable
final class Router {
    var tab = RootTab.home
    var isPlayerOpen = false
    private var paths: [RootTab: NavigationPath] = [:]

    subscript(tab: RootTab) -> NavigationPath {
        get { paths[tab] ?? NavigationPath() }
        set { paths[tab] = newValue }
    }

    /// Open an album, artist or playlist on the current tab.
    func show(_ page: some Hashable) {
        isPlayerOpen = false
        self[tab].append(page)
    }

    /// A song knows just its album's id.
    func showAlbum(of song: Song, in library: LibraryModel) {
        guard let id = song.albumId else { return }
        Task {
            guard let album = await library.album(id: id) else {
                return library.notices.fail("Can’t open the album", "The server didn’t send it.")
            }
            show(album)
        }
    }

    func showArtist(of song: Song) {
        guard let id = song.artistId else { return }
        show(Artist(id: id, name: song.artist ?? "—"))
    }
}

/// A tab's first page, and the pages that open from it.
struct TabPage<Root: View>: View {
    let tab: RootTab
    @ViewBuilder let root: Root
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router[tab]) {
            root
                .navigationDestination(for: LibrarySection.self) { section in
                    switch section {
                    case .albums: AlbumsView()
                    case .artists: ArtistsView()
                    case .songs: SongsView()
                    case .starred: StarredView()
                    }
                }
                .navigationDestination(for: Album.self) { AlbumView(album: $0) }
                .navigationDestination(for: Artist.self) { ArtistView(artist: $0) }
                .navigationDestination(for: Playlist.self) { PlaylistView(listed: $0) }
        }
    }
}
