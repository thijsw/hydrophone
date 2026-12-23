import Testing
import Foundation
@testable import Hydrophone

/// Opt-in tests that drive the real engine (muted) on the real output device,
/// streaming from the server in `HYDROPHONE_HOST/USER/PASS`. They cover what
/// the hermetic suite can't: the engine's side of pause, seek, queue edits
/// and end of queue.
@MainActor
@Suite(.serialized, .enabled(if: LiveServer.credentials != nil))
struct LivePlaybackTests {
    private func setUp() async throws -> (LiveEngine, [Song]) {
        let client = SubsonicClient(credentials: InMemoryCredentialStore(LiveServer.credentials))
        let songs = try await client.list(.randomSongs(size: 50), of: Song.self)
            .filter { (20...400).contains($0.duration ?? 0) }
        try #require(songs.count >= 3)
        return (await LiveEngine(client: client), songs)
    }

    /// Regression: seeking while paused started playback, and a preroll that
    /// filled up while paused never started once resumed.
    @Test(.timeLimit(.minutes(1))) func seekWhilePausedStaysPausedThenResumes() async throws {
        let (engine, songs) = try await setUp()
        await engine.play(songs[0], token: 1)
        try await engine.wait { $0 == .state(.playing) }
        await engine.service.pause()
        try await engine.wait { $0 == .state(.paused) }
        await engine.service.seek(to: 10)
        try await engine.wait { $0 == .state(.paused) }
        try await Task.sleep(for: .seconds(3))
        await engine.service.resume()
        try await engine.wait { $0 == .state(.playing) }
        let position = try await engine.nextPosition()
        #expect((9.9...11.5).contains(position))
        await engine.service.stop()
    }

    /// Queue edits after pre-buffering must decide what is heard next, then
    /// the queue ends cleanly.
    @Test(.timeLimit(.minutes(1))) func replacedSuccessorIsTheOneThatPlays() async throws {
        let (engine, songs) = try await setUp()
        await engine.play(songs[0], token: 1, from: Double(songs[0].duration!) - 12)
        try await engine.wait { $0 == .wantNext(1) }
        await engine.enqueue(songs[1], token: 2)
        try await Task.sleep(for: .seconds(1))
        await engine.service.invalidateNext()
        try await engine.wait { $0 == .wantNext(1) }
        await engine.enqueue(songs[2], token: 3)
        try await engine.wait { $0 == .entered(3) }
        #expect(!engine.log.contains(.entered(2)))
        await engine.service.stop()
    }

    /// "No more" can be taken back while the last track is still playing.
    @Test(.timeLimit(.minutes(1))) func endsOnceAndOnlyWhenNothingFollows() async throws {
        let (engine, songs) = try await setUp()
        await engine.play(songs[0], token: 1, from: Double(songs[0].duration!) - 7)
        try await engine.wait { $0 == .wantNext(1) }
        await engine.service.enqueueNoMore()
        await engine.service.invalidateNext()
        try await engine.wait { $0 == .wantNext(1) }
        await engine.service.enqueueNoMore()
        try await engine.wait { $0 == .ended }
        #expect(engine.log.filter { $0 == .ended }.count == 1)
    }
}

enum LiveServer {
    static var credentials: ServerCredentials? {
        let env = ProcessInfo.processInfo.environment
        guard let host = env["HYDROPHONE_HOST"].flatMap(URL.init(string:)),
              let user = env["HYDROPHONE_USER"], let pass = env["HYDROPHONE_PASS"] else { return nil }
        return ServerCredentials(baseURL: host, username: user, secret: pass, authMethod: .tokenSalt)
    }
}

/// A muted `PlaybackService` plus a cursor over its events.
@MainActor
final class LiveEngine {
    enum Event: Equatable { case state(PlaybackState), entered(Int), wantNext(Int), ended, failed(String) }

    let service: PlaybackService
    private(set) var log: [Event] = []
    private(set) var position: TimeInterval?
    private var cursor = 0

    init(client: SubsonicClient) async {
        // Tests must not reclock the user's audio hardware.
        let defaults = UserDefaults.standard
        var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["matchDeviceSampleRate"] = false
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)

        service = PlaybackService(client: client)
        await service.setVolume(0)
        let events = await service.events
        Task { [weak self] in
            for await event in events { self?.record(event) }
        }
    }

    private func record(_ event: PlaybackEvent) {
        switch event {
        case let .stateChanged(state): log.append(.state(state))
        case let .trackChanged(token): log.append(.entered(token))
        case let .wantNext(token): log.append(.wantNext(token))
        case .ended: log.append(.ended)
        case let .failed(message): log.append(.failed(message))
        case .outputChanged: break
        case let .position(time, _): position = time
        }
    }

    func play(_ song: Song, token: Int, from time: TimeInterval = 0) async {
        await service.play(songId: song.id, suffix: song.suffix,
                           duration: TimeInterval(song.duration ?? 0), token: token, from: time)
    }

    func enqueue(_ song: Song, token: Int) async {
        await service.enqueueNext(songId: song.id, suffix: song.suffix,
                                  duration: TimeInterval(song.duration ?? 0), token: token)
    }

    /// Wait for the next event (since the last match) satisfying `condition`.
    func wait(for condition: (Event) -> Bool) async throws {
        while true {
            while cursor < log.count {
                cursor += 1
                if condition(log[cursor - 1]) { return }
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func nextPosition() async throws -> TimeInterval {
        position = nil
        while position == nil { try await Task.sleep(for: .milliseconds(20)) }
        return position!
    }
}
