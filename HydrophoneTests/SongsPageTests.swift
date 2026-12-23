import Foundation
import Testing
@testable import Hydrophone

struct SongFilterTests {
    private let songs = [
        Song(id: "1", title: "So What", artist: "Miles Davis", album: "Kind of Blue", suffix: "flac",
             genres: [GenreRef(name: "Jazz"), GenreRef(name: "Modal")]),
        Song(id: "2", title: "Teardrop", artist: "Massive Attack", album: "Mezzanine", genre: "Trip-Hop",
             suffix: "flac"),
        Song(id: "3", title: "Archangel", artist: "Burial", album: "Untrue", genre: "Dubstep", suffix: "mp3"),
        Song(id: "4", title: "Untitled", suffix: "mp3")
    ]

    private func ids(_ filter: SongFilter) -> [String] { filter.apply(to: songs).map(\.id) }

    @Test func anEmptyFilterKeepsEverything() {
        #expect(!SongFilter().isActive)
        #expect(ids(SongFilter()) == ["1", "2", "3", "4"])
    }

    @Test func valuesWidenAndFacetsNarrow() {
        var filter = SongFilter()
        filter[.genre] = ["Modal", "Dubstep"]
        #expect(ids(filter) == ["1", "3"])
        filter.losslessOnly = true
        #expect(ids(filter) == ["1"])
        filter[.artist] = ["Burial"]
        #expect(ids(filter).isEmpty)
    }

    @Test func removingTheLastValueDeactivatesAFacet() {
        var filter = SongFilter()
        filter[.album].insert("Untrue")
        filter[.album].remove("Untrue")
        #expect(filter == SongFilter())
    }

    @Test func optionsFollowTheOtherFacets() {
        var filter = SongFilter()
        filter[.genre] = ["Jazz"]
        #expect(filter.options(for: .artist, in: songs).map(\.value) == ["Miles Davis"])
        #expect(filter.options(for: .genre, in: songs).map(\.value) == ["Dubstep", "Jazz", "Modal", "Trip-Hop"])
        filter[.artist] = ["Burial"]
        #expect(filter.options(for: .artist, in: songs)
                == [.init(value: "Burial", count: 0), .init(value: "Miles Davis", count: 1)])
    }
}

struct SongPagesTests {
    private func page(_ range: Range<Int>) -> [Song] { range.map { Song(id: "\($0)", title: "T") } }

    /// Whether each page left room for more, and what was collected.
    private func collect(_ list: [[Song]]) -> (more: [Bool], songs: [Song]) {
        var pages = SongPages()
        let more = list.map { pages.append($0) }
        return (more, pages.songs)
    }

    @Test func collectsUntilAnEmptyPage() {
        let result = collect([page(0..<200), page(200..<250), []])
        #expect(result.more == [true, true, false])
        #expect(result.songs.count == 250)
    }

    @Test func stopsOnAServerThatIgnoresTheOffset() {
        let result = collect([page(0..<500), page(0..<500)])
        #expect(result.more == [true, false])
        #expect(result.songs.count == 500)
    }
}

struct TrackSortingTests {
    private let songs = [
        Song(id: "b2", title: "x", artist: "björk", album: "B", track: 2),
        Song(id: "a1", title: "É", artist: "Air", album: "A", track: 1),
        Song(id: "b1", title: "f", artist: "Bjork", album: "B", track: 1)
    ]

    @Test func namesIgnoreCaseAndAccentsAndKeepAlbumOrder() {
        #expect(TrackColumn.artist.sorted(songs, ascending: true).map(\.id) == ["a1", "b1", "b2"])
        #expect(TrackColumn.artist.sorted(songs, ascending: false).map(\.id) == ["b1", "b2", "a1"])
        #expect(TrackColumn.title.sorted(songs, ascending: true).map(\.id) == ["a1", "b1", "b2"])
    }

    @Test func aBigLibrarySortsQuickly() {
        let library = (0..<50_000).map {
            Song(id: "\($0)", title: "Song \($0 * 7919 % 50_000)", artist: "Ärtist \($0 % 900)",
                 album: "Album \($0 % 4000)", track: $0 % 12)
        }
        let time = ContinuousClock().measure { _ = TrackColumn.artist.sorted(library, ascending: true) }
        print("SORT50K \(time)")
        #expect(time < .seconds(5))
    }
}

@MainActor
struct StartingQueueTests {
    private let library = (0..<5000).map { Song(id: "\($0)", title: "T", duration: 100) }

    @Test func aLongListIsCutAroundTheChosenSong() {
        let player = PlayerModel()
        for start in [0, 50, 2500, 4999] {
            player.play(tracks: library, startAt: start)
            #expect(player.currentTrack?.id == "\(start)")
            #expect(player.queue.count == PlayerModel.startLimit)
        }
        player.play(tracks: library, startAt: 2500)
        #expect(player.upNext.first?.id == "2501")
        #expect(player.upNext.count == 899)
    }

    @Test func shuffleDrawsFromTheWholeList() {
        let player = PlayerModel()
        player.shuffle = true
        player.play(tracks: library, startAt: 4000)
        #expect(player.currentTrack?.id == "4000")
        #expect(player.queue.count == PlayerModel.startLimit)
        #expect(player.queue.contains { Int($0.id) ?? 0 < 2000 })
    }
}
