import Foundation
import Testing
@testable import Hydrophone

/// What the app says about things that happen out of sight.
@MainActor
struct NoticeTests {
    /// Of a server that can't be reached.
    private func offlineLibrary() -> LibraryModel {
        let account = ServerCredentials(baseURL: URL(string: "http://127.0.0.1:9")!,
                                        username: "u", secret: "s", authMethod: .tokenSalt)
        return LibraryModel(client: SubsonicClient(credentials: InMemoryCredentialStore(account)))
    }

    @Test func refusedPlaylistEditSaysWhichAndFails() async {
        let library = offlineLibrary()
        library.playlists = [Playlist(id: "p", name: "Road Trip")]
        #expect(await library.addToPlaylist(id: "p", songIds: ["a"]) == false)
        #expect(library.notices.current?.isFailure == true)
        #expect(library.notices.current?.text.hasPrefix("Can’t add to “Road Trip”.") == true)
    }

    @Test func refusedStarSaysSo() async {
        let library = offlineLibrary()
        await library.setStarred(true, songIds: ["a"])
        #expect(library.notices.current?.isFailure == true)
    }

    @Test func queueingSaysWhatWasAdded() {
        let notices = Notices(), player = PlayerModel(notices: notices)
        player.enqueue([Song(id: "a", title: "A")])
        // The player appears: nothing to add to that.
        #expect(notices.current == nil)
        player.enqueue([Song(id: "b", title: "B")])
        #expect(notices.current?.text == "“B” added to the queue")
        player.playNext([Song(id: "c", title: "C"), Song(id: "d", title: "D")])
        #expect(notices.current?.text == "2 songs play next")
        #expect(notices.current?.isFailure == false)
    }

    @Test func nothingToPlaySaysSo() async {
        let library = offlineLibrary(), player = PlayerModel()
        let mixes = MixModel(library: library, player: player)
        mixes.play { [] }
        while mixes.isPreparing { await Task.yield() }
        #expect(library.notices.current?.isFailure == true)
        #expect(player.currentTrack == nil)
    }
}
