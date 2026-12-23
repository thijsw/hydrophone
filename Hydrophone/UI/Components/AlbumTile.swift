import SwiftUI

/// An album in a grid or shelf: a square cover as wide as its cell, with title
/// and subtitle beneath; opens the album. (A fixed-size cover would float in a
/// stretched grid cell.)
struct AlbumTile: View {
    let album: Album
    var subtitle: String?
    @Environment(Navigator.self) private var navigator
    @State private var hovering = false

    var body: some View {
        Button { navigator.openAlbum(album) } label: {
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { geo in
                    ArtworkView(coverArt: album.coverArt, cacheKey: album.artworkKey,
                                size: geo.size.width, cornerRadius: 8, title: album.name)
                }
                .aspectRatio(1, contentMode: .fit)
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.name).font(.geist(13, .medium)).foregroundStyle(.ink)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.geist(12)).foregroundStyle(.ink2)
                    }
                }
                .lineLimit(1)
            }
            // The hover plate bleeds out of the cell, so covers keep aligning
            // with the rest of the page.
            .background {
                RoundedRectangle(cornerRadius: 12).fill(.hover).padding(-8).opacity(hovering ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// An artist's round portrait with the name beneath; opens the artist.
struct ArtistTile: View {
    let artist: Artist
    @Environment(Navigator.self) private var navigator
    @State private var hovering = false

    var body: some View {
        Button { navigator.openArtist(artist) } label: {
            VStack(spacing: 8) {
                ArtworkView(coverArt: artist.coverArt, size: 96, cornerRadius: 48, title: artist.name)
                Text(artist.name).font(.geist(12, .medium)).foregroundStyle(.ink).lineLimit(1)
            }
            .frame(width: 96)
            .background {
                RoundedRectangle(cornerRadius: 12).fill(.hover).padding(-8).opacity(hovering ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
