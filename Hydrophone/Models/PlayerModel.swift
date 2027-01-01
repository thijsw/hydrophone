import Foundation
import Observation

/// Central source of truth for everything "now playing": current track, the
/// Up Next queue, transport state and position. Observed by the main window,
/// the menu-bar panel, and the system Now Playing center.
///
/// Queue/transport bookkeeping is synchronous and engine-independent (so it's
/// unit-testable without audio). When a `PlaybackService` is injected, intent is
/// forwarded to it; gapless advances are driven by its `.trackChanged` /
/// `.wantNext` events.
@MainActor
@Observable
final class PlayerModel {
    private(set) var currentTrack: Song?
    private(set) var queue: [Song] = []
    private(set) var currentIndex: Int?

    /// Two writers by design: play/skip write `.playing` optimistically (the
    /// instant space bar); the engine's `.stateChanged` is authoritative.
    private(set) var state: PlaybackState = .stopped
    var position: TimeInterval = 0
    var duration: TimeInterval = 0
    private(set) var lastError: String?

    var repeatMode: RepeatMode = .off {
        didSet {
            defaults?.set(repeatMode.rawValue, forKey: "repeatMode")
            syncSuccessor()
        }
    }
    var shuffle: Bool = false {
        didSet {
            guard oldValue != shuffle else { return }
            defaults?.set(shuffle, forKey: "shuffle")
            if shuffle { unshuffledOrder = queue }
            rebuildUpcoming()
            syncSuccessor()
        }
    }

    /// The order to go back to when shuffle is switched off. Without shuffle
    /// it's the queue's own, and this doesn't matter.
    @ObservationIgnored private var unshuffledOrder: [Song] = []
    /// Tracks given to the engine. Internal so tests can echo tokens back
    /// like the engine does.
    @ObservationIgnored private(set) var handoffs = HandoffLedger()
    var volume: Double = 1.0 {
        didSet {
            if volume > 0 {
                mutedVolume = nil
                // Not silence: a muted app would seem broken the next day.
                defaults?.set(volume, forKey: "volume")
            }
            forward { [volume] in await $0.setVolume(volume) }
        }
    }
    /// What to go back to after `toggleMute()`.
    @ObservationIgnored private var mutedVolume: Double?

    /// Remembers volume, shuffle and repeat between launches; nil in tests.
    @ObservationIgnored private var defaults: UserDefaults?

    /// Take up volume, shuffle and repeat as they were, and remember them.
    func remember(in defaults: UserDefaults) {
        if let saved = defaults.object(forKey: "volume") as? Double { volume = min(max(saved, 0), 1) }
        shuffle = defaults.bool(forKey: "shuffle")
        repeatMode = defaults.string(forKey: "repeatMode").flatMap(RepeatMode.init(rawValue:)) ?? .off
        self.defaults = defaults
    }

    /// Silence, or back to the volume before it. Where that isn't known (the
    /// slider was dragged to zero), a modest one: full volume would startle.
    func toggleMute() {
        if volume > 0 {
            let before = volume
            volume = 0
            mutedVolume = before
        } else {
            volume = mutedVolume ?? 0.3
        }
    }

    /// Playing as far as the user is concerned: audio is on, or on its way.
    var isPlaying: Bool { state == .playing || state == .buffering }

    /// Whether there is a queue at all: without one, its panel and the player bar
    /// are hidden. A queue always has a current track.
    var hasNowPlayingContent: Bool { currentTrack != nil }

    /// Upcoming tracks after the current one (the visible "Up Next").
    var upNext: ArraySlice<Song> {
        guard let index = currentIndex, index + 1 <= queue.count else { return [] }
        return queue[(index + 1)...]
    }

    // Internal (not private): PlayerModel+RemoteCommands.swift wires this.
    @ObservationIgnored let nowPlaying: NowPlayingCenter?
    @ObservationIgnored private let notices: Notices
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    private typealias Command = @Sendable (PlaybackService) async -> Void
    /// Intents on their way to the engine, delivered strictly in order (a
    /// task per call could let a pause overtake the play before it).
    @ObservationIgnored private var commands: AsyncStream<Command>.Continuation?
    // Internal (not private): the scrobbling logic lives in
    // PlayerModel+Scrobbling.swift and stored properties can't move with it.
    /// Reports plays to the server (`scrobble`): (songId, submission).
    /// Injected by Session; nil in tests.
    @ObservationIgnored let scrobbler: (@Sendable (String, Bool) async -> Void)?
    /// The current track's play has been recorded (once per track start).
    @ObservationIgnored var submittedScrobble = false
    // Internal (not private): play-queue persistence lives in
    // PlayerModel+PlayQueue.swift.
    /// Persists the play queue server-side (`savePlayQueue`). Injected by
    /// Session; nil in tests.
    @ObservationIgnored let queueStore: (@Sendable (PlayQueueSnapshot) async -> Void)?
    /// Wall-clock throttle for the periodic (position-driven) queue saves.
    @ObservationIgnored var lastQueueSave: Date = .distantPast
    /// Chains queue saves so rapid track-skips can't land out of order
    /// server-side (an older snapshot overwriting a newer one).
    @ObservationIgnored var queueSaveTask: Task<Void, Never>?
    /// The last session's queue is on its way.
    var isRestoring = false
    /// Where a restored queue resumes; consumed by the next stopped→play.
    @ObservationIgnored private(set) var resumePosition: TimeInterval = 0

    init(playback: PlaybackService? = nil, nowPlaying: NowPlayingCenter? = nil, notices: Notices = Notices(),
         scrobbler: (@Sendable (String, Bool) async -> Void)? = nil,
         queueStore: (@Sendable (PlayQueueSnapshot) async -> Void)? = nil) {
        self.nowPlaying = nowPlaying
        self.notices = notices
        self.scrobbler = scrobbler
        self.queueStore = queueStore
        if let playback { connect(to: playback) }
        wireRemoteCommands()
    }

    /// Fill an empty queue without starting playback: songs queued by hand, or
    /// the saved queue, which reappears paused, exactly as left. No-op once
    /// anything is queued or playing (a restore never interrupts).
    func cue(_ tracks: [Song], at index: Int = 0, position restored: TimeInterval = 0) {
        guard queue.isEmpty, state == .stopped, tracks.indices.contains(index) else { return }
        queue = tracks
        unshuffledOrder = tracks
        currentIndex = index
        currentTrack = tracks[index]
        submittedScrobble = false
        duration = TimeInterval(tracks[index].duration ?? 0)
        position = max(0, min(restored, duration))
        resumePosition = position
        publishNowPlaying(refreshArtwork: true)
    }

    // MARK: - Start / enqueue

    /// The queue is saved to the server on every track change, so playing from
    /// a whole library takes only the songs around the chosen one.
    static let startLimit = 1000

    /// Replace the queue and start playing at the given index.
    func play(tracks list: [Song], startAt start: Int = 0) {
        guard list.indices.contains(start) else { return }
        let (tracks, index) = startingQueue(from: list, at: start)
        queue = tracks
        unshuffledOrder = tracks
        setCurrent(index)
        if shuffle { rebuildUpcoming() }
        state = .playing
        startCurrent()
    }

    private func startingQueue(from list: [Song], at index: Int) -> ([Song], Int) {
        guard list.count > Self.startLimit else { return (list, index) }
        if shuffle {
            var others = list
            let chosen = others.remove(at: index)
            return ([chosen] + others.shuffled().prefix(Self.startLimit - 1), 0)
        }
        // Mostly what follows, with some to go back to.
        let first = min(max(0, index - Self.startLimit / 10), list.count - Self.startLimit)
        return (Array(list[first..<(first + Self.startLimit)]), index - first)
    }

    func playNext(_ tracks: [Song]) {
        guard let index = currentIndex else { return cue(tracks) }
        insertInQueue(tracks, at: index + 1)
        if let song = tracks.first {
            notices.say(tracks.count == 1 ? "“\(song.title)” plays next" : "\(songCount(tracks.count)) play next")
        }
    }

    func enqueue(_ tracks: [Song]) {
        guard currentIndex != nil else { return cue(tracks) }
        unshuffledOrder.append(contentsOf: tracks)
        queue.append(contentsOf: tracks)
        syncSuccessor()
        if let song = tracks.first {
            notices.say("\(tracks.count == 1 ? "“\(song.title)”" : songCount(tracks.count)) added to the queue")
        }
    }

    /// Right after the current song there, too: at the end, a song added with
    /// Play Next would move away when shuffle is switched off.
    private func insertInOriginalOrder(_ tracks: [Song]) {
        let anchor = currentTrack.flatMap(unshuffledOrder.firstIndex(of:)) ?? unshuffledOrder.count - 1
        unshuffledOrder.insert(contentsOf: tracks, at: anchor + 1)
    }

    // MARK: - Queue editing (Up Next)

    /// Jump to and play a specific queue index (hard start).
    func playFromQueue(at index: Int) { advanceManual(to: index) }

    /// Move queue items (SwiftUI `onMove`), keeping the current track tracked.
    /// Index bookkeeping is positional, never by song id — the same song can
    /// sit in the queue twice, and an id lookup would snap to the first copy.
    func moveQueue(from offsets: IndexSet, to destination: Int) {
        var positions = Array(queue.indices)
        positions.move(fromOffsets: offsets, toOffset: destination)
        remapPositions { positions.firstIndex(of: $0) }
        queue.move(fromOffsets: offsets, toOffset: destination)
        syncSuccessor()
    }

    /// Insert tracks at a specific queue position (drag-into-Up-Next),
    /// keeping the current track tracked.
    func insertInQueue(_ tracks: [Song], at index: Int) {
        guard !tracks.isEmpty else { return }
        let clamped = min(max(index, 0), queue.count)
        queue.insert(contentsOf: tracks, at: clamped)
        remapPositions { $0 >= clamped ? $0 + tracks.count : $0 }
        insertInOriginalOrder(tracks)
        syncSuccessor()
    }

    /// Apply a position transform (from a queue mutation) to every tracked
    /// position: the current entry and the entries handed to the engine.
    private func remapPositions(_ transform: (Int) -> Int?) {
        if let current = currentIndex { currentIndex = transform(current) }
        handoffs.remap(transform)
    }

    func removeFromQueue(at index: Int) {
        guard queue.indices.contains(index) else { return }
        let removingCurrent = index == currentIndex
        queue.remove(at: index)
        if removingCurrent {
            if queue.isEmpty {
                clearPlayback()
            } else {
                setCurrent(min(index, queue.count - 1))
                startCurrent()
            }
        } else {
            remapPositions { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
            syncSuccessor()
        }
    }

    /// Remove everything after the current track.
    func clearUpNext() {
        guard let index = currentIndex, index + 1 < queue.count else { return }
        queue.removeSubrange((index + 1)...)
        remapPositions { $0 > index ? nil : $0 }
        syncSuccessor()
    }

    /// Drop everything: for when the queue's songs no longer exist (the app
    /// moved to another server).
    func clearAll() {
        queue = []
        unshuffledOrder = []
        clearPlayback()
    }
}

// MARK: - Transport & internal transitions

extension PlayerModel {
    func togglePlayPause() {
        switch state {
        case .playing, .buffering:
            state = .paused
            forward { await $0.pause() }
            saveQueueIfNeeded(force: true)
        case .paused:
            state = .playing
            forward { await $0.resume() }
        case .stopped:
            guard currentTrack != nil else { return }
            state = .playing
            startCurrent(from: resumePosition)
            resumePosition = 0
        }
        publishNowPlaying()
    }

    func next() {
        guard let index = currentIndex else { return }
        if let target = linearNext(after: index) {
            advanceManual(to: target)
        } else {
            stopAtEnd()
        }
    }

    private func stopAtEnd() {
        forward { await $0.stop() }
        finish()
    }

    /// The queue has played out: the last song goes back to its start, rather
    /// than waiting at its end.
    private func finish() {
        state = .stopped
        position = 0
        resumePosition = 0
        saveQueueIfNeeded(force: true)
        publishNowPlaying()
    }

    func previous() {
        guard let index = currentIndex else { return }
        if position > 3 {
            seek(to: 0)
            return
        }
        let prev = index - 1
        if queue.indices.contains(prev) {
            advanceManual(to: prev)
        } else {
            seek(to: 0)
        }
    }

    func seek(to time: TimeInterval) {
        position = max(0, min(time, duration))
        let target = position
        if state == .stopped {
            // Nothing loaded (e.g. a restored queue): start here later.
            resumePosition = target
        } else {
            forward { await $0.seek(to: target) }
        }
        publishNowPlaying()
    }

    /// Cycle repeat: off → all → one → off.
    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    // MARK: - Internal transitions

    /// The single "this queue entry becomes the current track" transition,
    /// shared by manual starts and gapless advances. Now Playing publication
    /// is left to callers — the two paths publish at different points.
    private func setCurrent(_ index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        currentTrack = queue[index]
        duration = TimeInterval(queue[index].duration ?? 0)
        position = 0
        resumePosition = 0
        scrobbleTrackStarted()
        saveQueueIfNeeded(force: true)
    }

    /// Manual skip: hard-restart playback at `index` (a brief gap is expected).
    private func advanceManual(to index: Int) {
        guard queue.indices.contains(index) else { return }
        setCurrent(index)
        state = .playing
        startCurrent()
    }

    /// Engine-facing decode parameters for a queue entry, derived the same
    /// way for hard starts and gapless pre-buffering.
    private struct TrackHandoff: Sendable {
        let id: String, suffix: String?, duration: TimeInterval, gain: Float
    }

    private func handoff(for song: Song) -> TrackHandoff {
        .init(id: song.id, suffix: song.suffix,
              duration: TimeInterval(song.duration ?? 0), gain: replayGain(for: song))
    }

    private func startCurrent(from time: TimeInterval = 0) {
        // A hard start resets the engine's timeline; only the current entry
        // is handed over.
        handoffs.clear()
        guard let track = currentTrack, let index = currentIndex else { return }
        let token = handoffs.handOver(index)
        publishNowPlaying(refreshArtwork: true)
        let args = handoff(for: track)
        forward { await $0.play(songId: args.id, suffix: args.suffix, duration: args.duration,
                                token: token, from: time, gain: args.gain) }
    }

    /// Call after anything that can change what plays next: if the engine has
    /// already pre-buffered a different successor (it does so ~15 s early), or
    /// was told there is none, have it ask again.
    private func syncSuccessor() {
        guard handoffs.isOutdated(successor: autoNext(after:)) else { return }
        forward { await $0.invalidateNext() }
    }

    private func clearPlayback() {
        currentTrack = nil
        currentIndex = nil
        handoffs.clear()
        state = .stopped
        position = 0
        duration = 0
        forward { await $0.stop() }
        publishNowPlaying()
    }

    /// Successor for automatic (gapless) advance — honors repeat-one (loop).
    private func autoNext(after index: Int) -> Int? {
        if repeatMode == .one { return index }
        return linearNext(after: index)
    }

    /// Successor for manual skip — ignores repeat-one, honors repeat-all wrap.
    private func linearNext(after index: Int) -> Int? {
        let next = index + 1
        if queue.indices.contains(next) { return next }
        if repeatMode == .all, !queue.isEmpty { return 0 }
        return nil
    }

    /// Reorder the upcoming tracks for the current shuffle state. Turning
    /// shuffle off restores their original relative order.
    private func rebuildUpcoming() {
        guard let current = currentIndex else { return }
        guard current + 1 < queue.count else { return }
        let upcoming = Array(queue[(current + 1)...])
        queue.replaceSubrange((current + 1)..., with: shuffle ? upcoming.shuffled() : inOriginalOrder(upcoming))
    }

    private func inOriginalOrder(_ songs: [Song]) -> [Song] {
        let ranks = Dictionary(unshuffledOrder.enumerated().map { ($1.id, $0) }, uniquingKeysWith: min)
        return songs.sorted { ranks[$0.id, default: 0] < ranks[$1.id, default: 0] }
    }
}

// MARK: - Event loop & Now Playing

extension PlayerModel {
    private func connect(to playback: PlaybackService) {
        eventTask = Task { [weak self] in
            for await event in playback.events {
                self?.handle(event)
            }
        }
        let (stream, continuation) = AsyncStream.makeStream(of: Command.self)
        commands = continuation
        Task {
            for await command in stream { await command(playback) }
        }
    }

    /// Internal (not private) so tests can drive engine events directly.
    func handle(_ event: PlaybackEvent) {
        switch event {
        case let .stateChanged(newState):
            // The engine gave up (rather than being told to stop): the next
            // play picks up where it broke off.
            if newState == .stopped, state != .stopped { resumePosition = position }
            state = newState
            publishNowPlaying()
        case let .position(time, dur):
            position = time
            if dur > 0 { duration = dur }
            nowPlaying?.updateProgress(position: position, duration: duration, state: state)
            scrobbleIfPlayedEnough()
            saveQueueIfNeeded()
        case let .trackChanged(token):
            gaplessAdvance(to: token)
        case let .wantNext(token):
            provideNext(after: token)
        case .ended:
            finish()
        case let .failed(message):
            lastError = message
        }
    }

    /// Dismiss the surfaced playback error (the alert's binding).
    func clearError() { lastError = nil }

    /// The engine crossed a gapless boundary into a pre-buffered track.
    private func gaplessAdvance(to token: Int) {
        let expected = currentIndex.flatMap(autoNext(after:))
        guard let entered = handoffs.enter(token) else { return }
        guard let position = entered.position, position == expected else {
            // The queue changed too late for the engine to swap its
            // pre-buffered track: switch to the right one now.
            if let expected { advanceManual(to: expected) } else { stopAtEnd() }
            return
        }
        setCurrent(position)
        publishNowPlaying(refreshArtwork: true)
    }

    /// The engine asks for the successor to pre-buffer behind the track it
    /// knows as `token`.
    private func provideNext(after token: Int) {
        guard let anchor = handoffs.reopen(after: token) else { return }
        guard let target = (anchor.position ?? currentIndex).flatMap(autoNext(after:)) else {
            handoffs.noMore()
            forward { await $0.enqueueNoMore() }
            return
        }
        let args = handoff(for: queue[target])
        let next = handoffs.handOver(target)
        forward { await $0.enqueueNext(songId: args.id, suffix: args.suffix,
                                       duration: args.duration, token: next, gain: args.gain) }
    }

    // MARK: - Now Playing

    /// Publish current metadata to the system Now Playing center; a track
    /// change also refreshes the artwork (state syncs skip the fetch).
    private func publishNowPlaying(refreshArtwork: Bool = false) {
        nowPlaying?.update(track: currentTrack, state: state, position: position, duration: duration)
        guard refreshArtwork, let nowPlaying, let track = currentTrack else { return }
        Task { [weak self] in
            let image = await ArtworkCache.shared.image(coverArt: track.coverArt, cacheKey: track.artworkKey,
                                                        size: 600)
            // Skipping quickly: a slow fetch mustn't land on a later track.
            guard self?.currentTrack?.id == track.id else { return }
            nowPlaying.updateArtwork(image)
            // So that the next cover is there when its song is.
            guard let next = self?.upNext.first, next.artworkKey != track.artworkKey else { return }
            _ = await ArtworkCache.shared.image(coverArt: next.coverArt, cacheKey: next.artworkKey, size: 600)
        }
    }

    // MARK: - Helpers

    /// Forward intent to the playback service if present (no-op in tests).
    private func forward(_ action: @escaping Command) {
        commands?.yield(action)
    }
}
