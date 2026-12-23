import SwiftUI

/// Album cell for adaptive grids: a square cover that fills the grid cell's
/// width, with title + subtitle beneath. Sizing the cover to the cell (rather
/// than a fixed size) keeps covers flush with each other and the page inset —
/// a fixed-size cover in a stretched adaptive cell floats toward the center by
/// a title-length-dependent amount.
struct AlbumGridCell: View {
    let coverArt: String?
    var cacheKey: String?
    let title: String
    var subtitle: String?

    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ArtworkView(coverArt: coverArt, cacheKey: cacheKey,
                            size: geo.size.width, cornerRadius: 8, title: title)
            }
            .aspectRatio(1, contentMode: .fit)
            // Title and artist read as one tight block under the cover.
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.geist(13, .medium)).foregroundStyle(.ink).lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.geist(12)).foregroundStyle(.ink2).lineLimit(1)
                }
            }
        }
        // The hover plate bleeds out of the cell, so covers keep aligning with
        // the rest of the page.
        .background {
            RoundedRectangle(cornerRadius: 12).fill(.hover).padding(-8).opacity(hovering ? 1 : 0)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
