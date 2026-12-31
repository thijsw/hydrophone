import SwiftUI

/// What's playing, above the tabs.
struct MiniPlayer: View {
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router

    var body: some View {
        if let song = player.currentTrack {
            HStack(spacing: 0) {
                Button { router.isPlayerOpen = true } label: {
                    HStack(spacing: 12) {
                        ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey, size: 36,
                                    title: song.album ?? song.title)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(song.title).font(.geist(14, .medium)).foregroundStyle(.ink)
                            Text(song.artist ?? "—").font(.geist(12)).foregroundStyle(.ink2)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
                .accessibilityLabel("Open Player: \(song.title), \(song.artist ?? "unknown artist")")
                Button(player.isPlaying ? "Pause" : "Play",
                       systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.togglePlayPause() }
                    .buttonStyle(SymbolButtonStyle())
                Button("Next", systemImage: "forward.fill") { player.next() }
                    .buttonStyle(SymbolButtonStyle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.ink)
            .padding(.leading, 10).padding(.trailing, 8)
            // Its height is fixed.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }
}
