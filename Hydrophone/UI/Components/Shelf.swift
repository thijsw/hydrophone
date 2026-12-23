import SwiftUI

/// A titled row of tiles that scrolls sideways. `accessory` sits at the
/// header's trailing edge (e.g. Home's re-roll button).
struct Shelf<Accessory: View, Content: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionTitle(title)
                Spacer()
                accessory
            }
            .padding(.horizontal, 24)
            ScrollView(.horizontal, showsIndicators: false) {
                // Room around the tiles for their hover plates.
                HStack(alignment: .top, spacing: 20) { content }
                    .padding(.horizontal, 24).padding(.vertical, 10)
            }
        }
    }
}

extension Shelf where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}

struct AlbumShelf<Accessory: View>: View {
    let title: String
    let albums: [Album]
    @ViewBuilder var accessory: Accessory

    var body: some View {
        Shelf(title: title) { accessory } content: {
            ForEach(albums) { AlbumTile(album: $0, subtitle: $0.artist ?? "—").frame(width: 132) }
        }
    }
}

extension AlbumShelf where Accessory == EmptyView {
    init(title: String = "Albums", albums: [Album]) {
        self.init(title: title, albums: albums) { EmptyView() }
    }
}

/// Songs among other things on a scrolling page.
struct SongsSection: View {
    var title = "Songs"
    let tracks: [Song]
    let columns: [TrackColumn]
    /// Name to remember the sort order under.
    var autosaveKey: String?
    /// Remember how far the page was scrolled, too.
    var remembersScroll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title).padding(.horizontal, 24)
            TrackTableView(tracks: tracks, columns: columns, sortAutosaveKey: autosaveKey,
                           scrollAutosaveKey: remembersScroll ? autosaveKey : nil, fitsContent: true)
        }
    }
}
