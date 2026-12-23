import SwiftUI

/// Compact Now Playing panel shown from the menu-bar item (window style),
/// sharing the main window's PlayerModel, scrubber and transport row.
struct MenuBarPanel: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(spacing: 0) {
            ArtworkView(coverArt: player.currentTrack?.coverArt,
                        cacheKey: player.currentTrack?.artworkKey,
                        size: 208, cornerRadius: 10,
                        placeholderSymbol: "waveform")
                .shadow(color: .black.opacity(0.3), radius: 6, y: 3)

            Text(player.currentTrack?.title ?? "Not Playing")
                .font(.headline).lineLimit(1)
                .padding(.top, 12)
            Text(player.currentTrack?.artist ?? "—")
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                .padding(.top, 1)

            ScrubberBar()
                .padding(.top, 10)

            TransportCluster()
                .padding(.top, 8)
        }
        .padding(16)
        .frame(width: 240)
    }
}
