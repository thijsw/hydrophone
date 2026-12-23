import Foundation

// MARK: - Contents of an album or artist

extension LibraryModel {
    func songs(forAlbum id: String) async -> [Song] {
        (try? await client.object(.album(id: id), as: Album.self))?.song ?? []
    }

    /// The songs of several albums, album by album in the order given.
    func songs(forAlbums albums: [Album]) async -> [Song] {
        await withTaskGroup(of: (Int, [Song]).self) { group in
            for (index, album) in albums.enumerated() {
                group.addTask { (index, await self.songs(forAlbum: album.id)) }
            }
            var parts = [[Song]](repeating: [], count: albums.count)
            for await (index, songs) in group { parts[index] = songs }
            return parts.flatMap(\.self)
        }
    }

    /// The full album record for an id — used by "Go to Album" from a track,
    /// where only the song's `albumId` is at hand.
    func album(id: String) async -> Album? {
        try? await client.object(.album(id: id), as: Album.self)
    }

    func albums(forArtist id: String) async throws(SubsonicError) -> [Album] {
        try await client.object(.artist(id: id), as: Artist.self).album ?? []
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
