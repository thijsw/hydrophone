import SwiftUI

/// What can be done with an album without opening it, for its context menu.
struct AlbumMenuItems: View {
    let album: Album
    let showArtist: (Artist) -> Void
    @Environment(LibraryModel.self) private var library
    @Environment(MixModel.self) private var mixes

    // As the songs' menus call it.
    #if os(macOS)
    private static let artistTitle = "Go to Artist"
    #else
    private static let artistTitle = "Show Artist"
    #endif

    var body: some View {
        Group {
            Button("Play", systemImage: "play") { mixes.play(albums: [album]) }
            Button("Shuffle", systemImage: "shuffle") { mixes.play(albums: [album], shuffled: true) }
        }
        .disabled(mixes.isPreparing)
        Divider()
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { queue(next: true) }
        Button("Add to Queue", systemImage: "text.append") { queue(next: false) }
        Divider()
        let isStarred = library.isStarred(album: album)
        Button(isStarred ? "Unstar" : "Star", systemImage: isStarred ? "star.slash" : "star") {
            Task { await library.setAlbumStarred(!isStarred, albumId: album.id) }
        }
        if let id = album.artistId {
            Button(Self.artistTitle, systemImage: "music.mic") { showArtist(Artist(id: id, name: album.artist ?? "—")) }
        }
    }

    private func queue(next: Bool) {
        mixes.queue(next: next) { await library.songs(forAlbum: album.id) }
    }
}
