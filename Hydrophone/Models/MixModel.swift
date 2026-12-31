import Foundation
import Observation

/// Plays what isn't a list on screen: radio, shuffles, whole albums. The songs
/// are fetched first.
@MainActor
@Observable
final class MixModel {
    private let library: LibraryModel
    private let player: PlayerModel

    init(library: LibraryModel, player: PlayerModel) {
        self.library = library
        self.player = player
    }

    /// True while a mix is being assembled: the fetches take a moment.
    private(set) var isPreparing = false

    /// Fetch tracks and play them. One at a time, so an impatient second click
    /// can't stack another mix on the first.
    /// `inOrder` switches shuffle off, for mixes whose order is the point.
    func play(inOrder: Bool = true, _ fetch: @escaping () async -> [Song],
              from start: @escaping ([Song]) -> Int = { _ in 0 }) {
        guard !isPreparing else { return }
        isPreparing = true
        Task {
            defer { isPreparing = false }
            let tracks = await fetch()
            guard !tracks.isEmpty else { return sayNothingCame() }
            if inOrder { player.shuffle = false }
            player.play(tracks: tracks, startAt: start(tracks))
        }
    }

    /// Fetch tracks and put them in the queue: after the current song, or at the
    /// end.
    func queue(next: Bool, _ fetch: @escaping () async -> [Song]) {
        Task {
            let tracks = await fetch()
            guard !tracks.isEmpty else { return sayNothingCame() }
            if next { player.playNext(tracks) } else { player.enqueue(tracks) }
        }
    }

    private func sayNothingCame() {
        library.notices.fail("Can’t play this", "The server didn’t send any songs.")
    }

    /// Controls → Shuffle Library: a big random sample of the whole library.
    func shuffleLibrary() {
        play(inOrder: false) { await self.library.randomBatch() }
    }

    /// Start Radio from a song: the seed plays first, followed by the
    /// server's similar-songs mix (sonicSimilarity-backed on newer
    /// Navidrome). Falls back to the artist's mix when the song itself has
    /// no similarity data.
    func startRadio(from song: Song) {
        play {
            var mix = await self.library.similarSongs(id: song.id)
            if mix.isEmpty, let artistId = song.artistId {
                mix = await self.library.similarSongs(id: artistId)
            }
            if mix.isEmpty, let artistId = song.artistId {
                mix = await self.artistShuffle(artistId: artistId)
            }
            return [song] + mix.filter { $0.id != song.id }
        }
    }

    /// Artist radio: a similar-songs mix seeded by the artist, falling back
    /// to the server's top songs, then to a shuffle of the artist's own
    /// tracks — so the button always plays something, even on servers
    /// without a metadata agent (e.g. the demo server).
    func startRadio(from artist: Artist) {
        play {
            var mix = await self.library.similarSongs(id: artist.id)
            if mix.isEmpty { mix = await self.library.topSongs(artist: artist.name) }
            if mix.isEmpty { mix = await self.artistShuffle(artistId: artist.id) }
            return mix
        }
    }

    /// The artist's own tracks, shuffled (capped at 10 albums to bound the
    /// number of requests).
    private func artistShuffle(artistId: String) async -> [Song] {
        let albums = ((try? await library.albums(forArtist: artistId)) ?? []).shuffled().prefix(10)
        return await library.songs(forAlbums: Array(albums)).shuffled()
    }

    /// Albums to play at once, to bound the number of requests.
    static let albumLimit = 30

    /// Play albums front to back, or all their songs mixed.
    func play(albums: [Album], shuffled: Bool = false) {
        let some = Array((shuffled ? albums.shuffled() : albums).prefix(Self.albumLimit))
        play {
            let tracks = await self.library.songs(forAlbums: some)
            return shuffled ? tracks.shuffled() : tracks
        }
    }

    /// Controls → Shuffle Albums and the Albums-grid shuffle: whole albums
    /// back-to-back in random order (the gapless-friendly shuffle), honoring
    /// the grid's genre/decade filter.
    func shuffleAlbums() {
        play { await self.library.songs(forAlbums: await self.library.randomAlbums()) }
    }
}
