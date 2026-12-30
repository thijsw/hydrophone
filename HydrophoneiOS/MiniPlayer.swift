import SwiftUI

/// What's playing, above the tabs.
struct MiniPlayer: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        if let song = player.currentTrack {
            HStack(spacing: 0) {
                ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey, size: 36,
                            title: song.album ?? song.title)
                    .padding(.trailing, 12)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.geist(14, .medium)).foregroundStyle(.ink)
                    Text(song.artist ?? "—").font(.geist(12)).foregroundStyle(.ink2)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button(player.isPlaying ? "Pause" : "Play",
                       systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.togglePlayPause() }
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                Button("Next", systemImage: "forward.fill") { player.next() }
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .labelStyle(.iconOnly)
            .font(.system(size: 18))
            .buttonStyle(.plain)
            .foregroundStyle(.ink)
            .padding(.leading, 10).padding(.trailing, 8)
            // Its height is fixed.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }
}
