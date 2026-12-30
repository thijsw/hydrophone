import Foundation
import Observation

/// Tells at what time each upcoming track starts and the last one ends.
@MainActor
@Observable
final class QueueClock {
    /// When the current track ends (nil while that says nothing about the rest).
    private var currentEnd: Date?

    /// When each upcoming track starts, and as a last element when all end.
    func times(for upNext: some Sequence<Song>) -> [Date] {
        guard let currentEnd else { return [] }
        return upNext.reduce(into: [currentEnd]) { times, song in
            times.append(times[times.count - 1].addingTimeInterval(TimeInterval(song.duration ?? 0)))
        }
    }

    static func text(_ time: Date) -> String { time.formatted(date: .omitted, time: .shortened) }

    /// Follow anew when this changes.
    static func id(of player: PlayerModel) -> String {
        "\(player.currentIndex ?? -1)-\(player.isPlaying)-\(player.repeatMode)"
    }

    /// Reads the playhead now and then instead of observing it, which would
    /// redraw the list several times a second. Repeating has no end to tell.
    func follow(_ player: PlayerModel) async {
        while !Task.isCancelled {
            if player.currentTrack == nil || player.repeatMode != .off {
                currentEnd = nil
            } else {
                let end = Date.now.addingTimeInterval(max(player.duration - player.position, 0))
                if abs(end.timeIntervalSince(currentEnd ?? .distantPast)) > 5 { currentEnd = end }
            }
            try? await Task.sleep(for: .seconds(5))
        }
    }
}
