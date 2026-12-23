import SwiftUI

/// Play + Shuffle for a collection (album, playlist). While one of its tracks
/// is on, Play turns into a lit Pause.
struct PlayShuffleButtons: View {
    let tracks: [Song]
    @Environment(PlayerModel.self) private var player

    private var isPlaying: Bool {
        guard player.isPlaying, let current = player.currentTrack?.id else { return false }
        return tracks.contains { $0.id == current }
    }

    var body: some View {
        Group {
            Button(isPlaying ? "Pause" : "Play") {
                if isPlaying { player.togglePlayPause() } else { player.play(tracks: tracks) }
            }
            .buttonStyle(PillButtonStyle(kind: isPlaying ? .playing : .filled))

            Button("Shuffle") { player.play(tracks: tracks.shuffled()) }
                .buttonStyle(PillButtonStyle())
        }
        .disabled(tracks.isEmpty)
    }
}

/// "12 songs · 42:17" — the header subtitle for a track collection.
func trackSummary(_ tracks: [Song]) -> String {
    let songs = "\(tracks.count) song\(tracks.count == 1 ? "" : "s")"
    let total = tracks.reduce(0) { $0 + ($1.duration ?? 0) }
    return total > 0 ? "\(songs) · \(formatTime(total))" : songs
}
