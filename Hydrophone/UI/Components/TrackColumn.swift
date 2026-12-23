import SwiftUI

/// A selectable data column in the track list. The now-playing indicator and
/// favorite-star columns are always present (fixed-width affordances); these are
/// the content columns each call site opts into explicitly.
enum TrackColumn: String {
    case number, title, artist, album, year, genre, quality, plays, time

    struct Widths {
        let initial: CGFloat
        let min: CGFloat
        let max: CGFloat
    }

    var id: String { rawValue }
    /// Which columns make room first in a narrow table.
    static let expendable: [TrackColumn] = [.year, .genre, .quality, .plays, .album]
    var header: String {
        switch self {
        case .number: "#"
        case .title: "Title"
        case .artist: "Artist"
        case .album: "Album"
        case .year: "Year"
        case .genre: "Genre"
        case .quality: "Format"
        case .plays: "Plays"
        case .time: "Time"
        }
    }
    var widths: Widths {
        switch self {
        case .number: Widths(initial: 34, min: 30, max: 44)
        case .title: Widths(initial: 240, min: 140, max: 10_000)
        case .artist: Widths(initial: 170, min: 90, max: 10_000)
        case .album: Widths(initial: 170, min: 90, max: 10_000)
        case .year: Widths(initial: 58, min: 54, max: 80)
        case .genre: Widths(initial: 100, min: 60, max: 400)
        case .quality: Widths(initial: 76, min: 72, max: 120)
        case .plays: Widths(initial: 64, min: 56, max: 90)
        case .time: Widths(initial: 60, min: 58, max: 90)
        }
    }
    /// Cell/header text alignment: numbers center (they share the column
    /// with the centered now-playing speaker), times right, text left.
    var alignment: NSTextAlignment {
        switch self {
        case .number: .center
        case .year, .plays, .time: .right
        default: .left
        }
    }

    func text(of song: Song) -> String {
        switch self {
        case .number: song.track.map(String.init) ?? ""
        case .title: song.title
        case .artist: song.artist ?? "—"
        case .album: song.album ?? "—"
        case .year: song.year.map(String.init) ?? ""
        case .genre: song.displayGenre ?? "—"
        case .quality: song.formatLabel ?? ""
        case .plays: song.playCount.map(String.init) ?? ""
        case .time: formatTime(song.duration)
        }
    }
}
