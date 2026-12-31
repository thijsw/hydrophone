import Foundation

extension TrackColumn {
    /// Sort by this column. Equal songs stay in album order, whichever way the
    /// column runs. Every song's key is made once, up front: comparing names
    /// the localized way on each step takes far too long for a whole library.
    func sorted(_ tracks: [Song], ascending: Bool) -> [Song] {
        tracks.map { (song: $0, key: sortKey(of: $0)) }
            .sorted { lhs, rhs in
                if lhs.key.text != rhs.key.text { return (lhs.key.text < rhs.key.text) == ascending }
                if lhs.key.number != rhs.key.number { return (lhs.key.number < rhs.key.number) == ascending }
                return (lhs.key.album, lhs.key.position) < (rhs.key.album, rhs.key.position)
            }
            .map(\.song)
    }

    private struct SortKey {
        var text = ""
        var number = 0
        let album: String
        let position: Int
    }

    private func sortKey(of song: Song) -> SortKey {
        func folded(_ text: String?) -> String {
            (text ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                 locale: .current)
        }
        let position = (song.discNumber ?? 1) * 10_000 + (song.track ?? 0)
        var key = SortKey(album: folded(song.album), position: position)
        switch self {
        case .number: key.number = position
        case .title: key.text = folded(song.title)
        case .artist: key.text = folded(song.artist)
        case .album: key.text = key.album
        case .year: key.number = song.year ?? 0
        case .genre: key.text = folded(song.displayGenre)
        case .quality: key.number = song.qualityRank
        case .plays: key.number = song.playCount ?? 0
        case .time: key.number = song.duration ?? 0
        }
        return key
    }
}
