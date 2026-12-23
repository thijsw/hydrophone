import Foundation

/// Value types mirroring the OpenSubsonic JSON, kept close to the wire and
/// `Sendable` so they cross actor boundaries safely.

/// OpenSubsonic multi-genre entry. Newer servers (e.g. Navidrome 0.62) return a
/// `genres` array instead of the legacy single `genre` string.
struct GenreRef: Codable, Sendable, Hashable {
    var name: String
}

struct Song: Identifiable, Codable, Sendable, Hashable {
    let id: String
    var title: String
    var artist: String?
    var artistId: String?
    var album: String?
    var albumId: String?
    var coverArt: String?
    var duration: Int?
    var track: Int?
    var discNumber: Int?
    var year: Int?
    var genre: String?
    var bitRate: Int?
    var suffix: String?
    var contentType: String?
    var size: Int?
    var starred: Date?
    var genres: [GenreRef]?
    /// OpenSubsonic loudness tags, carried through by Navidrome when the
    /// files are tagged. Drives volume normalization (see ReplayGainMode).
    var replayGain: ReplayGainInfo?
    var playCount: Int?
    /// OpenSubsonic; servers send 0 for lossy files' bit depth.
    var bitDepth: Int?
    var samplingRate: Int?

    var isStarred: Bool { starred != nil }
    /// Genre for display, preferring the legacy field, then the OpenSubsonic array.
    var displayGenre: String? { genre ?? genres?.first?.name }

    /// File suffixes of lossless encodings, where the format says more than the
    /// (high, variable) bit rate.
    private static let losslessSuffixes: Set<String> = [
        "flac", "alac", "wav", "aif", "aiff", "ape", "dsf", "dff", "wv", "shn"
    ]

    var isLossless: Bool {
        suffix.map { Self.losslessSuffixes.contains($0.lowercased()) } ?? false || (bitDepth ?? 0) > 0
    }

    /// "16/44.1": bit depth and sample rate, for lossless files.
    var resolutionLabel: String? {
        guard isLossless, let bitDepth, bitDepth > 0, let samplingRate, samplingRate > 0 else { return nil }
        let rate = (Double(samplingRate) / 1000).formatted(.number.precision(.fractionLength(0...1))
            .locale(Locale(identifier: "en_US_POSIX")))
        return "\(bitDepth)/\(rate)"
    }

    /// Beyond CD resolution.
    var isHiRes: Bool { isLossless && ((bitDepth ?? 0) > 16 || (samplingRate ?? 0) > 48_000) }

    /// The one label a list has room for: the resolution where it's special,
    /// the format or bit rate otherwise.
    var formatLabel: String? { isHiRes ? resolutionLabel ?? qualityLabel : qualityLabel }

    /// Short encoding label for quality-minded listeners: the format name for
    /// lossless files ("FLAC", "AIFF"), the bit rate for lossy ones
    /// ("320 kbps"), the bare suffix as a fallback.
    var qualityLabel: String? {
        if isLossless, let suffix = suffix?.lowercased() {
            switch suffix {
            case "aif": return "AIFF"
            case "m4a", "mp4": return "ALAC"
            default: return suffix.uppercased()
            }
        }
        if let bitRate, bitRate > 0 { return "\(bitRate) kbps" }
        return suffix?.uppercased()
    }

    /// Sort key for the Quality column: lossless above any lossy bit rate.
    var qualityRank: Int {
        (isLossless ? 100_000 : 0) + (bitRate ?? 0)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, artist, artistId, album, albumId, coverArt, duration
        case track, discNumber, year, genre, genres, bitRate, suffix, contentType, size, starred
        case replayGain, playCount, bitDepth, samplingRate
    }
}

struct Album: Identifiable, Codable, Sendable, Hashable {
    let id: String
    var name: String
    var artist: String?
    var artistId: String?
    var coverArt: String?
    var songCount: Int?
    var duration: Int?
    var year: Int?
    var genre: String?
    var genres: [GenreRef]?
    var starred: Date?
    var playCount: Int?
    var song: [Song]?
    /// OpenSubsonic disc subtitles (TSST), present on getAlbum responses when
    /// the files are tagged. Feeds the disc headers on the album page.
    var discTitles: [DiscTitle]?

    var isStarred: Bool { starred != nil }
    var displayGenre: String? { genre ?? genres?.first?.name }

    /// Disc number → subtitle, for quick header lookup.
    var discSubtitles: [Int: String] {
        Dictionary(uniqueKeysWithValues: (discTitles ?? [])
            .compactMap { entry in
                guard let disc = entry.disc, let title = entry.title, !title.isEmpty else { return nil }
                return (disc, title)
            })
    }
}

struct DiscTitle: Codable, Sendable, Hashable {
    var disc: Int?
    var title: String?
}

/// Artwork cache identity (see ArtworkCache). Servers give every song its own
/// `coverArt` id even though all tracks of an album resolve to the same image,
/// so song and album surfaces share an album-scoped key: showing or playing a
/// track reuses art the album grid/page already fetched, and a queue of one
/// album costs a single download instead of one per row.
extension Song {
    var artworkKey: String? { albumId.map { "album:\($0)" } ?? coverArt }
}

extension Album {
    var artworkKey: String { "album:\(id)" }
}

struct Artist: Identifiable, Codable, Sendable, Hashable {
    let id: String
    var name: String
    var coverArt: String?
    var albumCount: Int?
    var starred: Date?
    var album: [Album]?

    var isStarred: Bool { starred != nil }
}

struct Genre: Codable, Sendable, Hashable, Identifiable {
    var value: String
    var songCount: Int?
    var albumCount: Int?

    var id: String { value }
}

struct Playlist: Identifiable, Codable, Sendable, Hashable {
    let id: String
    var name: String
    var owner: String?
    var `public`: Bool?
    var songCount: Int?
    var duration: Int?
    var comment: String?
    var changed: Date?
    var coverArt: String?
    var entry: [Song]?
}

/// OpenSubsonic `replayGain` on a song: gains are dB adjustments relative to
/// the reference loudness; peaks are linear sample maxima (1.0 = full scale).
struct ReplayGainInfo: Codable, Sendable, Hashable {
    var trackGain: Double?
    var albumGain: Double?
    var trackPeak: Double?
    var albumPeak: Double?
}
