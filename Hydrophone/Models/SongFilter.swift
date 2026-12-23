import Foundation

/// Narrows the Songs page. Values within a facet widen the result, facets
/// narrow each other: (Jazz or Soul) and lossless.
struct SongFilter: Equatable {
    enum Facet: String, CaseIterable, Identifiable {
        case genre, artist, album
        var id: Self { self }

        func values(of song: Song) -> [String] {
            switch self {
            case .genre: song.genres.map { $0.map(\.name) } ?? [song.genre].compactMap(\.self)
            case .artist: [song.artist].compactMap(\.self)
            case .album: [song.album].compactMap(\.self)
            }
        }
    }

    struct Option: Identifiable, Equatable {
        let value: String
        let count: Int
        var id: String { value }
    }

    private var chosen: [Facet: Set<String>] = [:]
    var losslessOnly = false

    var isActive: Bool { losslessOnly || !chosen.isEmpty }

    subscript(facet: Facet) -> Set<String> {
        get { chosen[facet] ?? [] }
        set { chosen[facet] = newValue.isEmpty ? nil : newValue }
    }

    func apply(to songs: [Song], ignoring ignored: Facet? = nil) -> [Song] {
        let facets = chosen.filter { $0.key != ignored }
        guard losslessOnly || !facets.isEmpty else { return songs }
        return songs.filter { song in
            (!losslessOnly || song.isLossless)
                && facets.allSatisfy { facet, values in facet.values(of: song).contains(where: values.contains) }
        }
    }

    /// What a facet offers, given what the others leave. Chosen values stay
    /// listed even when nothing is left of them, so they can be switched off.
    func options(for facet: Facet, in songs: [Song]) -> [Option] {
        var counts = Dictionary(uniqueKeysWithValues: self[facet].map { ($0, 0) })
        for song in apply(to: songs, ignoring: facet) {
            for value in facet.values(of: song) { counts[value, default: 0] += 1 }
        }
        return counts.map(Option.init)
            .sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
    }
}
