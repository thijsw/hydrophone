import Foundation
import Testing
@testable import Hydrophone

/// Playing something whose songs have to be fetched first.
@MainActor
struct MixTests {
    private let player = PlayerModel()
    private let mixes: MixModel

    init() {
        mixes = MixModel(library: LibraryModel(client: SubsonicClient(credentials: InMemoryCredentialStore())),
                         player: player)
    }

    private func finish() async {
        while mixes.isPreparing { await Task.yield() }
    }

    @Test func playsInOrderFromTheChosenSong() async {
        player.shuffle = true
        mixes.play { [Song(id: "a", title: "A"), Song(id: "b", title: "B")] } from: { _ in 1 }
        await finish()
        #expect(player.queue.map(\.id) == ["a", "b"])
        #expect(player.currentTrack?.id == "b")
        #expect(!player.shuffle)
    }

    @Test func ignoresASecondRequestWhileBusy() async {
        mixes.play { [Song(id: "first", title: "")] }
        mixes.play { [Song(id: "second", title: "")] }
        await finish()
        #expect(player.currentTrack?.id == "first")
    }

    @Test func anEmptyMixLeavesPlaybackAlone() async {
        player.play(tracks: [Song(id: "on", title: "")])
        mixes.play { [] }
        await finish()
        #expect(player.currentTrack?.id == "on")
    }
}
