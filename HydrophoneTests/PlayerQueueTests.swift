import Testing
import Foundation
@testable import Hydrophone

/// Queue / transport logic in PlayerModel (engine-independent for now).
@MainActor
struct PlayerQueueTests {
    private func songs(_ ids: [String]) -> [Song] {
        ids.map { Song(id: $0, title: "Title \($0)", duration: 100) }
    }

    @Test func playSetsCurrentTrackAndState() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2", "3"]), startAt: 1)
        #expect(player.currentTrack?.id == "2")
        #expect(player.isPlaying)
        #expect(player.duration == 100)
    }

    @Test func nextAdvancesAndStopsAtEnd() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2"]), startAt: 0)
        player.next()
        #expect(player.currentTrack?.id == "2")
        player.next()
        #expect(player.state == .stopped)
    }

    @Test func nextWrapsWhenRepeatAll() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2"]), startAt: 1)
        player.repeatMode = .all
        player.next()
        #expect(player.currentTrack?.id == "1")
    }

    @Test func previousRestartsTrackWhenPastThreshold() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2"]), startAt: 1)
        player.position = 10
        player.previous()
        #expect(player.currentTrack?.id == "2") // restarts, doesn't go back
        #expect(player.position == 0)
    }

    @Test func playNextInsertsAfterCurrent() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2"]), startAt: 0)
        player.playNext(songs(["9"]))
        #expect(player.queue.map(\.id) == ["1", "9", "2"])
    }

    /// Whatever is queued has a current song, or the player bar stays hidden.
    @Test func queueingIntoAnEmptyQueueWaitsForPlay() {
        for queueUp in [PlayerModel.enqueue, PlayerModel.playNext] {
            let player = PlayerModel()
            queueUp(player)(songs(["1", "2"]))
            #expect(player.currentTrack?.id == "1")
            #expect(player.upNext.map(\.id) == ["2"])
            #expect(!player.isPlaying)
            player.togglePlayPause()
            #expect(player.isPlaying)
            player.removeFromQueue(at: 1)
            player.removeFromQueue(at: 0)
            #expect(!player.hasNowPlayingContent)
        }
    }

    /// The manual-start and gapless-advance paths share one `becomeCurrent`
    /// transition — arriving at the same track either way must leave
    /// identical current-track state.
    @Test func manualStartAndGaplessAdvanceAgreeOnCurrentState() {
        let direct = PlayerModel()
        direct.play(tracks: songs(["1", "2"]), startAt: 1)

        let gapless = PlayerModel()
        gapless.play(tracks: songs(["1", "2"]), startAt: 0)
        gapless.engineWantsNext()                  // engine pre-buffers "2"
        gapless.engineCrossesBoundary()            // …and crosses into it

        #expect(gapless.currentTrack == direct.currentTrack)
        #expect(gapless.currentIndex == direct.currentIndex)
        #expect(gapless.duration == direct.duration)
        #expect(gapless.position == direct.position)
    }

    @Test func seekClampsToDuration() {
        let player = PlayerModel()
        player.play(tracks: songs(["1"]), startAt: 0)
        player.seek(to: 999)
        #expect(player.position == 100)
        player.seek(to: -5)
        #expect(player.position == 0)
    }

    /// Space during the initial buffering used to do nothing.
    @Test func canPauseWhileBuffering() {
        let player = PlayerModel()
        player.play(tracks: songs(["1"]))
        player.handle(.stateChanged(.buffering))
        #expect(player.isPlaying)
        player.togglePlayPause()
        #expect(player.state == .paused)
    }

    /// The alert must not claim playback stopped while buffered audio plays on.
    @Test func failureMessageLeavesTransportAlone() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2"]))
        player.handle(.failed("nope"))
        #expect(player.lastError == "nope")
        #expect(player.isPlaying)
        player.handle(.stateChanged(.stopped))
        #expect(player.state == .stopped)
    }

    /// Scrubbing a restored (not yet playing) track used to move the slider
    /// only: play still resumed from the saved position. And that position
    /// used to leak into the next track played.
    @Test func resumePointFollowsSeekAndTrack() {
        let player = PlayerModel()
        player.cue(songs(["a", "b"]), at: 0, position: 42)
        player.seek(to: 10)
        #expect(player.resumePosition == 10)
        player.next()
        #expect(player.resumePosition == 0)
    }

    @Test func clearAllForgetsQueueAndTrack() {
        let player = PlayerModel()
        player.play(tracks: songs(["1", "2"]))
        player.clearAll()
        #expect(player.currentTrack == nil)
        #expect(player.queue.isEmpty)
        #expect(player.state == .stopped)
    }
}

/// Stand-ins for the engine's side of the pull protocol, echoing tokens back
/// the way `PlaybackService` does.
@MainActor
extension PlayerModel {
    /// The engine finished decoding the last track it was given.
    func engineWantsNext() {
        guard let last = handoffs.entries.last else { return }
        handle(.wantNext(after: last.token))
    }

    /// Playback enters the first pre-buffered track.
    func engineCrossesBoundary() {
        guard handoffs.entries.count > 1 else { return }
        handle(.trackChanged(token: handoffs.entries[1].token))
    }

    @Test func aFinishedQueueGoesBackToTheStartOfItsLastSong() {
        let player = PlayerModel()
        player.play(tracks: [Song(id: "a", title: "A", duration: 100)])
        player.handle(.position(time: 100, duration: 100))
        player.handle(.ended)
        #expect(player.state == .stopped)
        #expect(player.position == 0)
        #expect(player.resumePosition == 0)
    }

    @Test func volumeShuffleAndRepeatOutliveTheApp() throws {
        let name = "PlayerQueueTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let player = PlayerModel()
        player.remember(in: defaults)
        #expect(player.volume == 1)
        player.volume = 0.4
        player.toggleMute()
        player.shuffle = true
        player.repeatMode = .all

        let next = PlayerModel()
        next.remember(in: defaults)
        // Not muted: that would seem broken the next day.
        #expect(next.volume == 0.4)
        #expect(next.shuffle)
        #expect(next.repeatMode == .all)
    }
}
