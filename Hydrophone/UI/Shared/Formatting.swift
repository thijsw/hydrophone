import Foundation

func formatTime(_ seconds: Int?) -> String {
    guard let seconds, seconds > 0 else { return "—" }
    return formatTime(TimeInterval(seconds))
}

/// A place in a song, so zero is a time like any other.
func formatTime(_ seconds: TimeInterval) -> String {
    String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
}

func songCount(_ count: Int) -> String {
    "\(count.formatted()) song\(count == 1 ? "" : "s")"
}

func albumCount(_ count: Int) -> String {
    "\(count.formatted()) album\(count == 1 ? "" : "s")"
}

func playCount(_ count: Int) -> String {
    "\(count.formatted()) play\(count == 1 ? "" : "s")"
}

/// "12 songs · 42:17", "1,204 songs · 3 days, 11 hr": what a list holds.
func trackSummary(_ tracks: [Song]) -> String {
    let songs = songCount(tracks.count)
    let total = tracks.reduce(0) { $0 + ($1.duration ?? 0) }
    guard total > 0 else { return songs }
    guard total >= 3600 else { return "\(songs) · \(formatTime(total))" }
    let time = Duration.seconds(total)
        .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
    return "\(songs) · \(time)"
}
