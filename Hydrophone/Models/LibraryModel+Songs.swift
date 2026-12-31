import Foundation

// MARK: - Every song in the library

/// Collects pages until one brings nothing new. That also ends the list on a
/// server with a smaller page limit, or one that ignores the offset.
struct SongPages {
    private(set) var songs: [Song] = []
    private(set) var received = 0
    private var seen: Set<String> = []

    /// Whether there may be more.
    mutating func append(_ page: [Song]) -> Bool {
        received += page.count
        let new = page.filter { seen.insert($0.id).inserted }
        songs += new
        return !new.isEmpty
    }
}

extension LibraryModel {
    /// The model owns the work, not the calling view: leaving the page halfway
    /// must not cut the list short.
    func loadSongsIfNeeded() {
        switch songsState {
        case .loading, .loaded: return
        case .idle, .failed: break
        }
        songsState = .loading
        let request = catalog
        Task {
            var pages = SongPages()
            var outcome: Load<Void> = .loaded(())
            do throws(SubsonicError) {
                while pages.append(try await songPage(from: pages.received)) {
                    guard request == catalog else { return }
                    songsReceived = pages.songs.count
                    // The first page shows at once and the rest together:
                    // sorting the table for every page would make it stutter.
                    if songs.isEmpty { songs = pages.songs }
                }
            } catch {
                outcome = .failed(error.userMessage)
            }
            var isSample = false
            if pages.songs.isEmpty {
                // Not every server lists all songs for an empty search.
                let sample = await randomBatch()
                isSample = !sample.isEmpty
                if isSample { outcome = .loaded(()) }
                _ = pages.append(sample)
            }
            guard request == catalog else { return }
            songs = pages.songs
            songsAreSample = isSample
            songsState = outcome
        }
    }

    private func songPage(from offset: Int) async throws(SubsonicError) -> [Song] {
        try await client.object(
            .search3(query: "", songCount: 500, songOffset: offset, albumCount: 0, artistCount: 0),
            as: SearchContent.self).song ?? []
    }
}
