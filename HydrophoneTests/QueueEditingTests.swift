import Testing
import Foundation
@testable import Hydrophone

/// Up Next queue editing + gapless successor logic in PlayerModel
/// (engine-independent).
@MainActor
struct QueueEditingTests {
    private func songs(_ ids: [String]) -> [Song] {
        ids.map { Song(id: $0, title: "Title \($0)", duration: 100) }
    }

    @Test func upNextIsTracksAfterCurrent() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3", "4"]), startAt: 1)
        #expect(player.upNext.map(\.id) == ["3", "4"])
    }

    @Test func removeFromQueueKeepsCurrentTracked() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3"]), startAt: 2)
        player.removeFromQueue(at: 0) // remove a track before current
        #expect(player.currentTrack?.id == "3")
        #expect(player.currentIndex == 1)
    }

    @Test func removeCurrentAdvancesToNext() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3"]), startAt: 1)
        player.removeFromQueue(at: 1) // remove current ("2")
        #expect(player.currentTrack?.id == "3")
    }

    @Test func removeLastCurrentStops() {
        let player = PlayerModel()
        player.play(tracks: songs(["1"]), startAt: 0)
        player.removeFromQueue(at: 0)
        #expect(player.currentTrack == nil)
        #expect(player.state == .stopped)
    }

    @Test func moveQueueReindexesCurrent() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3"]), startAt: 0)
        player.moveQueue(from: IndexSet(integer: 0), to: 3) // move "1" to the end
        #expect(player.queue.map(\.id) == ["2", "3", "1"])
        #expect(player.currentTrack?.id == "1")
        #expect(player.currentIndex == 2)
    }

    @Test func insertInQueueAtPositionKeepsCurrentTracked() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3"]), startAt: 1)
        player.insertInQueue(songs(["9", "8"]), at: 1) // insert before current
        #expect(player.queue.map(\.id) == ["1", "9", "8", "2", "3"])
        #expect(player.currentTrack?.id == "2")
        #expect(player.currentIndex == 3)
    }

    @Test func insertInQueueClampsIndex() {
        let player = PlayerModel()
        player.play(tracks: songs(["1"]), startAt: 0)
        player.insertInQueue(songs(["9"]), at: 42)
        #expect(player.queue.map(\.id) == ["1", "9"])
    }

    /// Regression: with shuffle ON, "Play Next" appended to the canonical
    /// order — so turning shuffle OFF banished the just-queued track to the
    /// end of upcoming instead of keeping it next.
    @Test func playNextDuringShuffleSurvivesShuffleOff() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3", "4"]), startAt: 0)
        player.shuffle = true
        player.playNext(songs(["9"]))
        #expect(player.queue[1].id == "9")
        player.shuffle = false
        #expect(player.queue.map(\.id) == ["1", "9", "2", "3", "4"])
    }

    /// Regression: a drag-insert with shuffle OFF must keep the canonical
    /// order mirroring the queue, so a later shuffle on→off round-trip
    /// restores the inserted position (not an append-at-end position).
    @Test func insertPositionSurvivesShuffleRoundTrip() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3"]), startAt: 0)
        player.insertInQueue(songs(["9"]), at: 1)
        player.shuffle = true
        player.shuffle = false
        #expect(player.queue.map(\.id) == ["1", "9", "2", "3"])
    }

    /// Shuffling and back used to forget how the queue had been rearranged.
    @Test func reorderingSurvivesShuffleRoundTrip() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3", "4"]), startAt: 0)
        player.moveQueue(from: IndexSet(integer: 3), to: 1)
        player.shuffle = true
        player.shuffle = false
        #expect(player.queue.map(\.id) == ["1", "4", "2", "3"])
    }

    @Test func clearUpNextTrimsAfterCurrent() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3", "4"]), startAt: 1)
        player.clearUpNext()
        #expect(player.queue.map(\.id) == ["1", "2"])
        #expect(player.upNext.isEmpty)
    }

    @Test func playFromQueueJumpsToIndex() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3"]), startAt: 0)
        player.playFromQueue(at: 2)
        #expect(player.currentTrack?.id == "3")
        #expect(player.isPlaying)
    }

    // MARK: - Duplicate songs in the queue
    // Index bookkeeping must be positional: an id lookup snaps to the first
    // copy of a duplicated song.

    @Test func removeBeforeCurrentDuplicateKeepsCurrentEntry() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B", "A"]), startAt: 2) // playing the 2nd "A"
        player.removeFromQueue(at: 1) // remove "B"
        #expect(player.queue.map(\.id) == ["A", "A"])
        #expect(player.currentIndex == 1) // still the 2nd "A", not the 1st
    }

    @Test func moveQueueWithDuplicatesKeepsCurrentEntry() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B", "A"]), startAt: 2) // playing the 2nd "A"
        player.moveQueue(from: IndexSet(integer: 1), to: 0) // move "B" to front
        #expect(player.queue.map(\.id) == ["B", "A", "A"])
        #expect(player.currentIndex == 2) // followed the entry, not the id
    }

    @Test func insertBeforeCurrentDuplicateShiftsCurrent() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "A"]), startAt: 1) // playing the 2nd "A"
        player.insertInQueue(songs(["9"]), at: 1)
        #expect(player.queue.map(\.id) == ["A", "9", "A"])
        #expect(player.currentIndex == 2)
    }

    @Test func playFromQueueSelectsTheDuplicateEntry() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B", "A"]), startAt: 0)
        player.playFromQueue(at: 2) // the 2nd "A"
        #expect(player.currentIndex == 2)
        #expect(player.upNext.isEmpty)
    }

    @Test func nextAdvancesIntoSameSong() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "A", "B"]), startAt: 0)
        player.next()
        #expect(player.currentIndex == 1) // same song, next entry
        #expect(player.currentTrack?.id == "A")
    }

    // MARK: - Gapless events vs. queue edits
    // The engine pre-buffers a successor ~15 s early. An edit after that must
    // still decide what plays next; what the engine had lined up doesn't.

    @Test func playNextBeatsThePrebufferedTrack() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B", "C"]))
        player.engineWantsNext()                      // pre-buffers "B"
        player.playNext(songs(["X"]))
        player.engineCrossesBoundary()                // too late to swap: enters "B"
        #expect(player.currentTrack?.id == "X")
        #expect(player.currentIndex == 1)
    }

    @Test func removedPrebufferedTrackDoesNotPlay() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B", "C"]))
        player.engineWantsNext()
        player.removeFromQueue(at: 1)
        player.engineCrossesBoundary()
        #expect(player.currentTrack?.id == "C")
    }

    @Test func clearingUpNextStopsAfterCurrent() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B"]))
        player.engineWantsNext()
        player.clearUpNext()
        player.engineCrossesBoundary()
        #expect(player.currentTrack?.id == "A")
        #expect(player.state == .stopped)
    }

    /// Asked again after an invalidation, the model answers for the new queue
    /// and advances into it without a restart.
    @Test func reaskedSuccessorFollowsTheEditedQueue() throws {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B"]))
        let current = try #require(player.handoffs.entries.first)
        player.engineWantsNext()
        player.playNext(songs(["X"]))
        player.handle(.wantNext(after: current.token))
        #expect(player.handoffs.entries.map(\.position) == [0, 1])
        player.engineCrossesBoundary()
        #expect(player.currentTrack?.id == "X")
        #expect(player.handoffs.entries.map(\.position) == [1])   // advanced, not restarted
    }

    @Test func boundaryFollowsPrebufferedEntryAfterRemovalBeforeIt() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B", "C", "D"]), startAt: 1)
        player.engineWantsNext()                      // pre-buffers "C" (pos 2)
        player.removeFromQueue(at: 0)                 // queue: B C D — "C" now pos 1
        player.engineCrossesBoundary()
        #expect(player.currentTrack?.id == "C")
        #expect(player.currentIndex == 1)
    }

    @Test func successorIsComputedFromTheMovedEntry() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B", "C"]))
        player.moveQueue(from: IndexSet(integer: 0), to: 3) // queue: B C A, playing "A"
        player.engineWantsNext()                      // "A" is last → no successor
        #expect(player.handoffs.entries.count == 1)
    }

    @Test func staleEventFromBeforeAHardRestartIsIgnored() throws {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B", "C"]))
        player.engineWantsNext()
        let stale = try #require(player.handoffs.entries.last)
        player.playFromQueue(at: 2)
        player.handle(.trackChanged(token: stale.token))
        #expect(player.currentTrack?.id == "C")
    }

    @Test func repeatOneLoopsAsANewPlay() {
        let player = PlayerModel()
        player.play(tracks: songs(["A", "B"]))
        player.engineWantsNext()                      // pre-buffers "B"
        player.repeatMode = .one
        player.handle(.wantNext(after: player.handoffs.entries[0].token))
        player.submittedScrobble = true
        player.engineCrossesBoundary()
        #expect(player.currentTrack?.id == "A")
        #expect(!player.submittedScrobble)            // each loop counts
    }
}
