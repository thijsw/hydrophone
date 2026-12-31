import Foundation

/// Rows of a track list: the tracks, with a header above each disc where there
/// are several. In the Mac's table all external index semantics (selection
/// binding, onPlay, drag) stay in *displayed*-track space; the coordinator's
/// delegate methods translate.
enum TrackTableRow: Hashable {
    case header(DiscHeader)
    case track(Int)   // index into the displayed track order

    static func build(tracks: [Song], headers: [Int: String]?) -> [TrackTableRow] {
        let plain = tracks.indices.map(TrackTableRow.track)
        guard let headers else { return plain }
        let discs = Set(tracks.map { $0.discNumber ?? 1 })
        guard discs.count > 1 else { return plain }
        var rows: [TrackTableRow] = []
        var current: Int?
        for (index, track) in tracks.enumerated() {
            let disc = track.discNumber ?? 1
            if disc != current {
                current = disc
                rows.append(.header(DiscHeader(disc: disc, subtitle: headers[disc])))
            }
            rows.append(.track(index))
        }
        return rows
    }
}

/// What a disc's header says.
struct DiscHeader: Hashable {
    let disc: Int
    var subtitle: String?
}
