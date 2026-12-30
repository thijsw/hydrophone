import SwiftUI

/// Play + Shuffle for a collection (album, playlist). While one of its tracks
/// is on, Play turns into a lit Pause.
struct PlayShuffleButtons: View {
    let tracks: [Song]
    /// Share the width they get.
    var isWide = false
    @Environment(PlayerModel.self) private var player

    private var isPlaying: Bool {
        guard player.isPlaying, let current = player.currentTrack?.id else { return false }
        return tracks.contains { $0.id == current }
    }

    var body: some View {
        Group {
            Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                if isPlaying { player.togglePlayPause() } else { player.play(tracks: tracks) }
            }
            .buttonStyle(PillButtonStyle(kind: isPlaying ? .playing : .filled, isWide: isWide))

            Button("Shuffle", systemImage: "shuffle") { player.play(tracks: tracks.shuffled()) }
                .buttonStyle(PillButtonStyle(isWide: isWide))
        }
        .disabled(tracks.isEmpty)
    }
}
