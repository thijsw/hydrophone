import Foundation

// MARK: - Contents of an album, artist or genre

extension LibraryModel {
    func songs(forAlbum id: String) async -> [Song] {
        (try? await client.object(.album(id: id), as: Album.self))?.song ?? []
    }

    /// The full album record for an id — used by "Go to Album" from a track,
    /// where only the song's `albumId` is at hand.
    func album(id: String) async -> Album? {
        try? await client.object(.album(id: id), as: Album.self)
    }

    func albums(forArtist id: String) async -> [Album] {
        (try? await client.object(.artist(id: id), as: Artist.self))?.album ?? []
    }

    func songs(forGenre genre: String) async -> [Song] {
        // The server caps a page at 500. Bounded so an all-"Rock" library
        // doesn't turn one click into hundreds of requests.
        var songs: [Song] = []
        while songs.count < 5_000, !Task.isCancelled {
            let page: [Song] = await fetchList(.songsByGenre(genre, count: 500, offset: songs.count))
            songs += page
            if page.count < 500 { break }
        }
        return songs
    }

}

// MARK: - Discovery (artist info, radio mixes, album shuffle)

extension LibraryModel {
    /// Bio + similar artists for the artist page. Best-effort: nil simply
    /// hides the extras (servers without a metadata agent return little).
    func artistInfo(id: String) async -> ArtistInfo? {
        try? await client.object(.artistInfo2(id: id, count: 12), as: ArtistInfo.self)
    }

    /// Similar-song mix seeding Start Radio. `id` may be a song or artist id.
    func similarSongs(id: String, count: Int = 50) async -> [Song] {
        await fetchList(.similarSongs2(id: id, count: count))
    }

    /// Radio fallback for servers with no similarity data for an artist.
    func topSongs(artist name: String, count: Int = 50) async -> [Song] {
        await fetchList(.topSongs(artist: name, count: count))
    }

    /// Random whole albums for Shuffle Albums, honoring the active grid
    /// filter. Without one the server randomizes; genre/year are list types
    /// with no random order, so sample a large filtered page client-side.
    func randomAlbums(count: Int = 12) async -> [Album] {
        let endpoint: Endpoint
        switch albumFilter {
        case .none:
            endpoint = .albumList2(type: "random", size: count, offset: 0)
        case let .genre(name):
            endpoint = .albumList2(type: "byGenre", size: 200, offset: 0, genre: name)
        case let .years(from, through):
            endpoint = .albumList2(type: "byYear", size: 200, offset: 0,
                                   fromYear: from, toYear: through)
        }
        let albums: [Album] = await fetchList(endpoint)
        if case .none = albumFilter { return albums }
        return Array(albums.shuffled().prefix(count))
    }
}
