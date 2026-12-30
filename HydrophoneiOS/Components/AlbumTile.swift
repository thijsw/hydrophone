import SwiftUI

/// An album in a grid or shelf: a cover as wide as its cell, with title and
/// subtitle beneath; opens the album.
struct AlbumTile: View {
    let album: Album
    var subtitle: String?

    var body: some View {
        NavigationLink(value: album) {
            VStack(alignment: .leading, spacing: 8) {
                GeometryReader { geo in
                    ArtworkView(coverArt: album.coverArt, cacheKey: album.artworkKey,
                                size: geo.size.width, cornerRadius: 8, title: album.name)
                }
                .aspectRatio(1, contentMode: .fit)
                VStack(alignment: .leading, spacing: 1) {
                    Text(album.name).font(.geist(15, .medium)).foregroundStyle(.ink)
                    Text(subtitle ?? "").font(.geist(13)).foregroundStyle(.ink2)
                }
                .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// An artist's round portrait with the name beneath; opens the artist.
struct ArtistTile: View {
    let artist: Artist

    var body: some View {
        NavigationLink(value: artist) {
            VStack(spacing: 8) {
                ArtworkView(coverArt: artist.coverArt, size: 104, cornerRadius: 52, title: artist.name)
                Text(artist.name).font(.geist(14, .medium)).foregroundStyle(.ink).lineLimit(1)
            }
            .frame(width: 104)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
