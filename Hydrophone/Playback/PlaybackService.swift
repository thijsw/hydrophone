// swiftlint:disable file_length
// The playback engine's state (timeline spans, engine graph, device routing)
// is one actor by design; splitting it across files would mean exposing its
// private state. Kept whole, with extensions marking the functional areas.
import Foundation
import Accelerate
import AVFoundation
import CoreAudio
import AudioToolbox
import os

/// Owns the `AVAudioEngine` graph and drives the progressive decode
/// pipeline. Achieves **gapless** playback by decoding every track to one
/// canonical output format and scheduling consecutive tracks back-to-back on a
/// single `AVAudioPlayerNode` (no stop between tracks), pre-buffering the next
/// track via a pull model.
///
/// Coordination with `PlayerModel`:
/// - `play(...)` hard-starts a track (used for first play, manual skip, seek).
/// - When a track finishes decoding, the service emits `.wantNext(after:)`;
///   `PlayerModel` replies with `enqueueNext(...)` (or `enqueueNoMore()`).
/// - The pre-buffered successor is held back from the node until shortly before
///   the boundary, so `invalidateNext()` can still swap it when the queue changes.
/// - As playback crosses a track boundary the service emits `.trackChanged`.
/// - `.ended` fires only when the final track finishes with no successor.
///
/// Tracks are identified by the caller's `token`, echoed back in events.
actor PlaybackService {
    private static let log = Logger(subsystem: "app.hydrophone", category: "playback")

    let events: AsyncStream<PlaybackEvent>
    private let continuation: AsyncStream<PlaybackEvent>.Continuation

    private let client: SubsonicClient
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    /// Fallback timeline format when rate matching is off.
    private let baseFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    /// The current timeline's format — one format per gapless timeline so a
    /// single player node plays tracks back-to-back. With rate matching on,
    /// each hard start re-derives it from the track's native sample rate;
    /// followers decode (resampling only if they differ) into this format.
    private var canonicalFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    /// Format the node is currently connected to the mixer with.
    private var connectedFormat: AVAudioFormat?
    private var engineConnected = false

    /// "Match hardware sample rate" preference (Settings → Playback); default
    /// on — the audiophile behavior (Audirvana/Roon-style): the DAC runs at
    /// the music's native rate, so nothing resamples along the way.
    private var matchRateEnabled: Bool {
        UserDefaults.standard.object(forKey: "matchDeviceSampleRate") == nil
            || UserDefaults.standard.bool(forKey: "matchDeviceSampleRate")
    }

    /// Everything needed to decode one track onto the gapless timeline.
    private struct DecodeRequest {
        let songId: String
        var suffix: String?
        let duration: TimeInterval
        let token: Int
        /// Where in the track this span starts.
        var seekBase: TimeInterval = 0
        /// Linear ReplayGain multiplier baked into this span's buffers.
        let gain: Float
        /// First track of a hard-started timeline (as opposed to a follower
        /// pre-buffered behind one).
        var timelineStart = true
        /// Stream via forced server transcoding (a decode-failure retry) —
        /// seeks must stay on the transcoded stream.
        var forceTranscode = false
    }

    /// A contiguous region of the node's output timeline belonging to one track.
    private struct TrackSpan {
        /// Identifies this span to its decode loop. Never reused, so a loop
        /// whose span is gone (hard reset, replaced successor) finds nothing.
        let serial: Int
        var request: DecodeRequest
        /// Valid once committed.
        var startFrame: AVAudioFramePosition = 0
        /// Frames received from the decoder, whether held or scheduled.
        var frameCount: AVAudioFramePosition = 0
        /// Buffers go straight to the node. A follower starts uncommitted:
        /// its audio is held, because the node can't unschedule.
        var committed: Bool
        var decodeComplete = false
    }

    /// Where the player node is in its start/pause lifecycle for the current
    /// hard start. `.preroll` buffers audio before starting the node
    /// (prevents startup underruns/crackle while the network+decoder ramp
    /// up); its `paused` flag holds a pause requested before the node ever
    /// started.
    private enum Transport: Equatable {
        case idle                  // after hardReset; nothing scheduled
        case preroll(paused: Bool) // buffers accumulating; node not started
        case playing
        case paused

        /// The node has been started for this timeline (playing or paused).
        var hasStarted: Bool { self == .playing || self == .paused }
        /// A pause is in effect, whether the node ever started or not.
        var isPausedish: Bool { self == .paused || self == .preroll(paused: true) }
    }

    /// Where the decode feed is relative to the queue. Orthogonal to
    /// `Transport`: the feed can be exhausted while audio still plays out.
    private enum Supply: Equatable {
        case decoding      // a decode is in flight (or about to be)
        case awaitingNext  // decode done; .wantNext emitted, awaiting reply
        case exhausted     // enqueueNoMore — the timeline has no successor
    }

    private var spans: [TrackSpan] = []
    private var cumulativeFrames: AVAudioFramePosition = 0
    private var outstandingBuffers = 0
    /// The uncommitted follower's decoded audio (only the last span can be one).
    private var held: [AVAudioPCMBuffer] = []
    private var lastSerial = 0
    /// Serial of the span last announced as current.
    private var reportedSerial: Int?
    /// Furthest playhead seen on this timeline. The node's clock is gone while
    /// the engine is paused and after config changes; this isn't.
    private var lastSample: AVAudioFramePosition = 0
    /// The timeline was cut short by an unrecoverable failure: play out what's
    /// buffered, then stop (rather than report a natural end).
    private var failed = false
    /// When the last recovery ran; config-change echoes provoked by the
    /// recovery itself (engine rebuild, format renegotiation) are swallowed.
    private var lastRecovery: ContinuousClock.Instant?

    private var generation = 0
    private var transport: Transport = .idle
    private var supply: Supply = .decoding
    private var volume: Float = 1.0
    /// Commit a held follower once this little scheduled audio remains.
    private var commitFrames: AVAudioFramePosition {
        AVAudioFramePosition(canonicalFormat.sampleRate * 5.0)
    }
    /// Seconds of audio to buffer before starting playback.
    private var prerollFrames: AVAudioFramePosition {
        AVAudioFramePosition(canonicalFormat.sampleRate * 2.0)
    }

    private var decodeTask: Task<Void, Never>?
    /// Wakes a throttled decode loop (see `throttleReadAhead`): resumed when
    /// a buffer finishes playing or the timeline is torn down. One slot is
    /// enough — at most one decode loop exists at a time, and all access is
    /// actor-isolated. `Task.cancel()` cannot interrupt a checked
    /// continuation, so the `hardReset` signal is what guarantees a stale
    /// throttled loop always wakes, finds its span gone, and releases
    /// its loader.
    private var drainSignal: CheckedContinuation<Void, Never>?
    private var positionTask: Task<Void, Never>?
    private var activity: (any NSObjectProtocol)?

    #if os(macOS)
    /// Persisted UID of the chosen output device (nil = system default).
    private var outputDeviceUID: String?
    /// Device the output unit is currently pointed at.
    private var appliedDeviceID: AudioDeviceID?
    /// Watches the system device list: `AVAudioEngineConfigurationChange` does
    /// NOT fire when a *pinned* device vanishes (the output unit just goes
    /// dead), so device arrivals/departures need their own listener.
    private var deviceListObserver: AudioSystemObserver?
    #else
    private var session: AudioSession?
    /// An interruption stopped the music, so its end may bring it back.
    private var isInterrupted = false
    #endif

    init(client: SubsonicClient) {
        self.client = client
        let (stream, continuation) = AsyncStream.makeStream(of: PlaybackEvent.self)
        self.events = stream
        self.continuation = continuation
        #if os(macOS)
        let savedUID = UserDefaults.standard.string(forKey: "outputDeviceUID")
        self.outputDeviceUID = (savedUID?.isEmpty == false) ? savedUID : nil
        #endif
        engine.attach(node)
        // Rebuild on output route changes (default device changed, device
        // unplugged, hardware format changed) so playback follows the new route.
        _ = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            Task { await self?.handleConfigChange() }
        }
        // The device-list observer is installed lazily (see startObservingDevices):
        // actor stored properties can't be written from the nonisolated init.
    }

    /// Install the listener for what else can happen to the output
    /// (idempotent). Called once the engine first connects — before that
    /// there's nothing to re-route.
    private func startObservingDevices() {
        #if os(macOS)
        guard deviceListObserver == nil else { return }
        deviceListObserver = AudioSystemObserver { [weak self] in
            Task { await self?.handleDevicesChanged() }
        }
        #else
        guard session == nil else { return }
        session = AudioSession { [weak self] event in
            Task { await self?.handle(event) }
        }
        #endif
    }

}

// MARK: - Intent

extension PlaybackService {
    /// Hard-start a track from `time` seconds in (default 0). Resets the gapless
    /// timeline. Used for first play and manual skip.
    func play(songId: String, suffix: String?, duration: TimeInterval, token: Int,
              from time: TimeInterval = 0, gain: Float = 1) {
        play(DecodeRequest(songId: songId, suffix: suffix, duration: duration, token: token,
                           seekBase: time, gain: gain))
    }

    private func play(_ request: DecodeRequest) {
        generation += 1
        hardReset()
        transport = .preroll(paused: false)
        // With matching off, new timelines return to the fixed base format.
        if !matchRateEnabled { canonicalFormat = baseFormat }
        emit(.stateChanged(.buffering))
        if request.seekBase > 0 { emit(.position(time: request.seekBase, duration: request.duration)) }
        startDecode(request)
    }

    /// Re-open `span`'s track at `time`, keeping a pause in effect. The way to
    /// seek (the stream has no random access) and to leave a wedged graph.
    private func restart(_ span: TrackSpan, at time: TimeInterval) {
        let wasPaused = transport.isPausedish
        var request = span.request
        request.seekBase = time
        request.timelineStart = true
        play(request)
        if wasPaused { pause() }
    }

    /// Provide the next track to pre-buffer (reply to `.wantNext`).
    func enqueueNext(songId: String, suffix: String?, duration: TimeInterval, token: Int,
                     gain: Float = 1) {
        guard supply == .awaitingNext else { return }
        supply = .decoding
        startDecode(DecodeRequest(songId: songId, suffix: suffix, duration: duration, token: token,
                                  gain: gain, timelineStart: false))
    }

    /// No successor — the current track is the last one (reply to `.wantNext`).
    func enqueueNoMore() {
        guard supply == .awaitingNext else { return }
        supply = .exhausted
        finishIfDrained()
    }

    /// The queue changed after the last hand-off: forget the pre-buffered
    /// successor (or the "no more" answer) and ask again. A follower already
    /// committed to the node stays; `PlayerModel` corrects at the boundary.
    func invalidateNext() {
        guard transport != .idle, !failed, let last = spans.last else { return }
        if !last.committed {
            decodeTask?.cancel()
            spans.removeLast()
            held = []
            // Wake the cancelled loop if it's throttled, so it can exit.
            signalDrain()
            requestNext()
        } else if supply == .exhausted {
            requestNext()
        }
    }

    func pause() {
        #if os(iOS)
        isInterrupted = false
        #endif
        switch transport {
        case .playing:
            lastSample = playedFrames
            node.pause()
            transport = .paused
            stopPositionUpdates()
        case .preroll(paused: false):
            // The node hasn't started; hold the pause so the preroll
            // threshold doesn't start it (resume() lifts this).
            transport = .preroll(paused: true)
        case .preroll(paused: true), .paused, .idle:
            return
        }
        // A running engine keeps the output device's IO going even with the
        // node paused, which costs power and keeps the Mac from sleeping.
        engine.pause()
        endActivity()
        emit(.stateChanged(.paused))
    }

    func resume() {
        switch transport {
        case .paused:
            guard startEngine() else { return }
            node.play()
            transport = .playing
            beginActivity()
            startPositionUpdates()
            emit(.stateChanged(.playing))
        case .preroll(paused: true):
            transport = .preroll(paused: false)
            emit(.stateChanged(.buffering))
            // The preroll may have filled while paused, in which case no
            // further buffer will arrive to start the node.
            startNodeIfReady()
        case .playing, .idle, .preroll(paused: false):
            break
        }
    }

    func stop() {
        generation += 1
        hardReset()
        engine.pause()
        endActivity()
        emit(.stateChanged(.stopped))
    }

    func setVolume(_ value: Double) {
        volume = Float(max(0, min(1, value)))
        engine.mainMixerNode.outputVolume = volume
    }

}

// MARK: - Decode pipeline

extension PlaybackService {
    private func startDecode(_ request: DecodeRequest) {
        lastSerial += 1
        let serial = lastSerial
        if request.gain != 1 {
            Self.log.info("replaygain \(request.gain, privacy: .public) for \(request.songId, privacy: .public)")
        }
        spans.append(TrackSpan(serial: serial, request: request, committed: request.timelineStart))
        decodeTask = Task { [weak self] in await self?.runDecode(serial) }
    }

    private func spanIndex(_ serial: Int) -> Int? { spans.firstIndex { $0.serial == serial } }

    /// How one pass over a track's stream ended.
    private enum DecodeOutcome {
        case finished
        /// Nothing playable in the stream.
        case undecodable(String)
        /// The transfer broke off.
        case interrupted(String, canResume: Bool)
    }

    /// Waits before each attempt to resume a broken transfer. Together well
    /// under the buffered read-ahead, so a brief network drop is inaudible.
    private static let resumeDelays: [Duration] = [.milliseconds(500), .seconds(2), .seconds(4)]

    /// Decode a span to completion: resumes broken transfers where they left
    /// off, and falls back to server transcoding for formats Core Audio can't
    /// stream. Both happen in place, so the timeline never notices.
    private func runDecode(_ serial: Int) async {
        var retries = Self.resumeDelays[...]
        while let index = spanIndex(serial), !Task.isCancelled {
            let received = spans[index].frameCount
            let outcome = await decodePass(serial, startingAt: received)
            guard let index = spanIndex(serial), !Task.isCancelled else { return }
            let request = spans[index].request

            switch outcome {
            case .finished:
                decodeComplete(serial)
                return
            case let .undecodable(message):
                if Self.shouldRetryViaTranscode(alreadyForced: request.forceTranscode,
                                                userFormat: TranscodePrefs.current().format) {
                    Self.log.info("can't decode \(request.songId, privacy: .public); retrying via server transcoding")
                    spans[index].request.forceTranscode = true
                    // The retried stream is mp3, whatever the file's suffix says.
                    spans[index].request.suffix = "mp3"
                    continue
                }
                emit(.failed(message))
                // One bad track in a queue is skipped; a run of them isn't
                // worth racing through.
                if request.timelineStart || spans.suffix(3).allSatisfy({ $0.frameCount == 0 }) {
                    cutShort()
                } else {
                    commit()
                    decodeComplete(serial)
                }
                return
            case let .interrupted(message, canResume):
                // Progress since the last break earns a fresh set of retries.
                if spans[index].frameCount > received { retries = Self.resumeDelays[...] }
                let established = spans[index].frameCount > 0 || !request.timelineStart
                guard canResume, established, let delay = retries.popFirst() else {
                    emit(.failed(message))
                    cutShort()
                    return
                }
                Self.log.info("transfer interrupted (\(message, privacy: .public)); resuming")
                try? await Task.sleep(for: delay)
            }
        }
    }

    /// Stream and decode the span's track once, from `received` frames into it.
    private func decodePass(_ serial: Int, startingAt received: AVAudioFramePosition) async -> DecodeOutcome {
        guard let index = spanIndex(serial) else { return .finished }
        let request = spans[index].request
        let start = request.seekBase + Double(received) / canonicalFormat.sampleRate
        let target: (url: URL, skipSeconds: TimeInterval)
        do {
            target = try await streamTarget(for: request, from: start)
        } catch {
            return .interrupted(error.userMessage, canResume: false)
        }

        // Rate matching: a timeline-starting track decodes at its own native
        // rate (no resample; schedule() reconfigures the chain when the first
        // buffer arrives). Everything after joins the running timeline's
        // format so gapless scheduling stays on one node.
        let chooseOutput: (@Sendable (AVAudioFormat) -> AVAudioFormat)? =
            (request.timelineStart && received == 0 && matchRateEnabled)
                ? { @Sendable source in
                    AVAudioFormat(standardFormatWithSampleRate: source.sampleRate, channels: 2)
                        ?? source
                }
                : nil
        let source = ProgressiveAudioSource(outputFormat: canonicalFormat,
                                            skipSeconds: target.skipSeconds,
                                            chooseOutput: chooseOutput)
        source.open(fileTypeHint: audioFileTypeHint(forSuffix: request.suffix))
        let decoded = source.buffers
        let consume = Task { [weak self] in
            for await box in decoded { await self?.schedule(box.buffer, serial: serial) }
        }
        let interruption = await pump(url: target.url, into: source, serial: serial, received: received)
        source.finish()
        await consume.value

        if let interruption { return interruption }
        if let message = source.failureMessage { return .undecodable(message) }
        let isEmpty = spanIndex(serial).map { spans[$0].frameCount == 0 } ?? false
        return isEmpty ? .undecodable("Could not decode this track.") : .finished
    }

    /// Parse at most this many bytes between read-ahead checks. URLSession
    /// can deliver jumbo coalesced chunks (seen right after a suspend/resume
    /// cycle: ~4 MB ≈ 2+ minutes of mp3 in one callback); parsing one whole
    /// would blow far past the read-ahead cap in a single step — and the
    /// resulting minutes-long transfer suspension outlived the server's idle
    /// timeout, truncating the track. Slicing keeps the cap honest and the
    /// suspend windows short (~7 s).
    private static let parseSliceBytes = 64 * 1024

    /// Stream the URL's bytes into the decoder, bounded by the read-ahead
    /// throttle; stops early when the span is gone or the decoder has declared
    /// the stream undecodable. Returns why the transfer broke off, if it did.
    private func pump(url: URL, into source: ProgressiveAudioSource,
                      serial: Int, received: AVAudioFramePosition) async -> DecodeOutcome? {
        let loader = DataStreamLoader()
        var first = true
        do {
            for try await chunk in loader.stream(from: url) {
                if first {
                    first = false
                    // What actually came down the wire — the server may ignore
                    // our format request (per-player transcoding profiles).
                    let magic = chunk.prefix(8).map { String(format: "%02x", $0) }.joined()
                    Self.log.info("stream first bytes: \(magic, privacy: .public)")
                }
                var start = chunk.startIndex
                while start < chunk.endIndex {
                    await throttleReadAhead(loader: loader, source: source, serial: serial, received: received)
                    if spanIndex(serial) == nil || Task.isCancelled { return nil }
                    let end = min(start + Self.parseSliceBytes, chunk.endIndex)
                    source.parse(chunk.subdata(in: start..<end))
                    start = end
                    // Undecodable: no point downloading the rest.
                    if source.failureMessage != nil { return nil }
                }
            }
            return nil
        } catch let error as SubsonicError {
            // The server answered, but not with audio (e.g. a deleted file).
            return .undecodable(error.userMessage)
        } catch {
            return .interrupted(SubsonicError.transport(from: error).userMessage, canResume: true)
        }
    }

    /// Resolve the stream URL and the client-side skip to start at `time`.
    /// A decode-failure retry forces transcoding regardless of the user
    /// preference (mp3 — every server encodes it). Server-side `timeOffset`
    /// only seeks *transcoded* streams, in whole seconds; for original files
    /// the server ignores it (plays from the start), so those decode from 0.
    /// Either way, output up to the exact start point is discarded.
    private func streamTarget(for request: DecodeRequest, from time: TimeInterval) async throws(SubsonicError)
        -> (url: URL, skipSeconds: TimeInterval) {
        let prefs = TranscodePrefs.current()
        let format = request.forceTranscode ? (prefs.format ?? "mp3") : prefs.format
        let offset = format == nil ? 0 : Int(time)
        let url = try await client.streamURL(
            songId: request.songId, format: format, maxBitRate: prefs.maxBitRate,
            timeOffset: offset > 0 ? offset : nil)
        return (url, time - Double(offset))
    }

    /// Pure decision (unit-tested): formats Core Audio can't stream (Ogg
    /// Vorbis, MP4s with their index at the end) usually CAN be transcoded
    /// server-side — so do that once, instead of telling the user to.
    static func shouldRetryViaTranscode(alreadyForced: Bool, userFormat: String?) -> Bool {
        !alreadyForced && userFormat == nil
    }

    // MARK: - Bounded read-ahead

    /// Cap how far decoding/scheduling runs ahead of the playhead. Both are well
    /// above the pre-roll so playback starts and never starves, but small enough
    /// to avoid scheduling a whole track in one burst (which starved the audio IO
    /// thread → a dropped cycle → a click) and to bound memory.
    private var maxReadAheadFrames: AVAudioFramePosition { AVAudioFramePosition(canonicalFormat.sampleRate * 15) }
    private var minReadAheadFrames: AVAudioFramePosition { AVAudioFramePosition(canonicalFormat.sampleRate * 8) }

    /// Frames decoded but not yet played (the true buffered look-ahead):
    /// what's scheduled on the node beyond the playhead, plus what `source`
    /// has yielded that the consumer hasn't scheduled yet. Counting only the
    /// scheduled part let decode race a whole track ahead whenever the
    /// consume task lagged the parser — the throttle guard read a stale low
    /// number, so `loader.pause()` came too late for TCP back-pressure and
    /// a full track of PCM could pile up in the buffer stream.
    private func readAheadFrames(including source: ProgressiveAudioSource,
                                 serial: Int, received: AVAudioFramePosition) -> AVAudioFramePosition {
        let scheduled = cumulativeFrames - playedFrames
        let waiting = held.reduce(0) { $0 + AVAudioFramePosition($1.frameLength) }
        let arrived = spanIndex(serial).map { spans[$0].frameCount - received } ?? 0
        return scheduled + waiting + (source.yieldedFrames - arrived)
    }

}

// MARK: - Output device

extension PlaybackService {
    #if os(macOS)
    /// Choose the output device by UID (nil = system default). Persists and
    /// applies immediately if the engine is live.
    func setOutputDevice(uid: String?) {
        outputDeviceUID = (uid?.isEmpty == false) ? uid : nil
        UserDefaults.standard.set(outputDeviceUID, forKey: "outputDeviceUID")
        guard engineConnected else { return }
        reapplyRoute(force: true)
    }
    #endif

    /// The one decision point for every route/config change: recover live
    /// playback (a live property swap wedges the graph silently when the new
    /// device's hardware format differs — seen with a USB DAC; rebuilding +
    /// restarting at the playhead costs a sub-second gap but is reliable on
    /// every device), or just re-point the graph; if the triggering event stopped
    /// the engine, starting the node starts it again.
    private func reapplyRoute(force: Bool) {
        if transport.hasStarted {
            recoverPlayback(force: force)
        } else {
            applyOutputDevice()
        }
    }

    #if os(macOS)
    /// Point the engine's output unit at the selected device (or the current
    /// system default when none is chosen / the chosen one is gone).
    private func applyOutputDevice() {
        guard let audioUnit = engine.outputNode.audioUnit else { return }
        let resolved = outputDeviceUID.flatMap { AudioOutputDevices.deviceID(forUID: $0) }
        guard var dev = resolved ?? AudioOutputDevices.defaultOutputID() else { return }
        let status = AudioUnitSetProperty(audioUnit, kAudioOutputUnitProperty_CurrentDevice,
                                          kAudioUnitScope_Global, 0, &dev,
                                          UInt32(MemoryLayout<AudioDeviceID>.size))
        if status != noErr {
            Self.log.error("set output device failed: \(status)")
        } else {
            appliedDeviceID = dev
            matchDeviceRateIfEnabled()
        }
    }

    /// Rate matching: run the output device's hardware clock at the timeline's
    /// sample rate (closest supported), so macOS doesn't resample on the way
    /// out. Applied wherever a device is (re)applied, so device switches and
    /// recoveries keep the match.
    private func matchDeviceRateIfEnabled() {
        guard matchRateEnabled, let dev = appliedDeviceID else { return }
        // AirPlay endpoints run a fixed network clock (44.1 kHz for classic
        // AirPlay); poking their nominal rate at best does nothing and at
        // worst glitches the stream. Let macOS resample for those.
        guard AudioOutputDevices.transportType(dev) != kAudioDeviceTransportTypeAirPlay else { return }
        let target = canonicalFormat.sampleRate
        guard let best = AudioOutputDevices.bestSupportedRate(for: target, on: dev),
              let current = AudioOutputDevices.nominalSampleRate(of: dev),
              abs(current - best) > 0.5 else { return }
        // The hardware rate switch fires config-change notifications; treat
        // them as echoes of this deliberate change, not something to recover from.
        lastRecovery = .now
        if AudioOutputDevices.setNominalSampleRate(best, on: dev) {
            Self.log.info("output device sample rate: \(current, privacy: .public) → \(best, privacy: .public) Hz")
        } else {
            Self.log.error("failed to set device sample rate \(best, privacy: .public) Hz")
        }
    }
    #else
    /// The system picks the output; the app only has to claim it.
    private func applyOutputDevice() {
        do {
            try AudioSession.activate()
        } catch {
            Self.log.error("activating the audio session failed: \(error)")
        }
    }

    private func handle(_ event: AudioSession.Event) {
        switch event {
        case .interrupted:
            let wasPlaying = transport == .playing || transport == .preroll(paused: false)
            pause()
            isInterrupted = wasPlaying
        case let .available(resume):
            guard isInterrupted else { return }
            isInterrupted = false
            if resume { self.resume() }
        case .outputLost:
            pause()
        }
    }
    #endif

    /// Engine I/O config changed (default device switched, hardware format
    /// changed, route rebuilt). The engine stops itself, and the node's clock
    /// and scheduled buffers can't be trusted afterwards — restarting in place
    /// stranded the read-ahead (a system-default switch froze pinned
    /// playback). Recover fully; the echo guard in recoverPlayback keeps the
    /// notifications this recovery provokes from looping.
    private func handleConfigChange() {
        guard engineConnected else { return }
        Self.log.info("""
        config change (started=\(self.transport.hasStarted, privacy: .public), \
        engineRunning=\(self.engine.isRunning, privacy: .public), \
        nodePlaying=\(self.node.isPlaying, privacy: .public))
        """)
        // Unforced: recovery-provoked echoes must be swallowed (see
        // recoverPlayback's guard).
        reapplyRoute(force: false)
    }

    #if os(macOS)
    /// A device appeared or disappeared. Only Hydrophone's own pinned route is
    /// touched — the system default (and other apps) are never altered. If the
    /// pinned device vanished, recover onto the fallback; if it came back (or
    /// the effective target otherwise changed), re-pin live.
    private func handleDevicesChanged() {
        guard engineConnected else { return }
        let resolved = outputDeviceUID.flatMap { AudioOutputDevices.deviceID(forUID: $0) }
        let target = resolved ?? AudioOutputDevices.defaultOutputID()
        guard let target, target != appliedDeviceID else { return }
        // Whether the pinned device vanished (graph wedged on dead hardware)
        // or returned (re-pin may cross hardware formats), a live property
        // swap isn't trustworthy — rebuild and resume at the playhead.
        Self.log.info("output route target changed; recovering")
        reapplyRoute(force: true)
    }
    #endif

    /// Rebuild the route and hard-restart the current track at the playhead —
    /// the reliable way out of a render graph wedged by any route/config
    /// change (reuses the seek path). Keeps the paused state. `force` is for
    /// deliberate switches; unforced calls (config-change notifications)
    /// within a second of a recovery are treated as its echoes and swallowed.
    private func recoverPlayback(force: Bool = false) {
        if !force, let last = lastRecovery, last.duration(to: .now) < .seconds(1) {
            Self.log.info("config-change echo swallowed")
            return
        }
        lastRecovery = .now
        let active = activeSpan()
        let position = active.map(position(in:)) ?? 0
        engine.stop()
        applyOutputDevice()
        // Started right away, so the notifications it provokes fall inside
        // the echo window above.
        if !transport.isPausedish { try? engine.start() }
        guard let active else { return }
        Self.log.info("recovering playback (force=\(force, privacy: .public)) at \(position, privacy: .public)s")
        restart(active, at: position)
    }

}

// MARK: - Scheduling

extension PlaybackService {
    /// Back-pressure: once we're `maxReadAheadFrames` ahead, pause the network
    /// transfer and decoding until playback drains the buffer to
    /// `minReadAheadFrames`, then resume. Suspending frees the actor so
    /// scheduling, buffer completions, and position ticks keep running.
    private func throttleReadAhead(loader: DataStreamLoader, source: ProgressiveAudioSource,
                                   serial: Int, received: AVAudioFramePosition) async {
        let ahead = readAheadFrames(including: source, serial: serial, received: received)
        guard ahead >= maxReadAheadFrames else { return }
        let seconds = Double(ahead) / canonicalFormat.sampleRate
        Self.log.debug("read-ahead throttle engaged at \(seconds, format: .fixed(precision: 1), privacy: .public)s")
        loader.pause()
        // A drain signal is a hint, not a guarantee — the loop re-checks its
        // condition, so a spurious wake just suspends again. Scheduling moves
        // frames from pending to scheduled without changing the total, so
        // only playback progress (bufferCompleted) releases the loop.
        while spanIndex(serial) != nil, !Task.isCancelled,
              readAheadFrames(including: source, serial: serial, received: received) >= minReadAheadFrames {
            await withCheckedContinuation { drainSignal = $0 }
        }
        loader.resume()
    }

    private func signalDrain() {
        drainSignal?.resume()
        drainSignal = nil
    }

    /// Idempotent graph readiness for a buffer's format: adopt a new native
    /// rate (rate matching), reconnect the node when the connected rate
    /// differs, then connect/volume/route/observe/prepare on first use.
    private func ensureEngineReady(for format: AVAudioFormat) {
        // A timeline-starting decode can arrive in a new native rate (rate
        // matching): adopt it and rebuild the node connection for it.
        if format.sampleRate != canonicalFormat.sampleRate {
            canonicalFormat = format
        }
        if engineConnected, connectedFormat?.sampleRate != canonicalFormat.sampleRate {
            engine.stop()
            engine.disconnectNodeOutput(node)
            engineConnected = false
        }

        if !engineConnected {
            engine.connect(node, to: engine.mainMixerNode, format: canonicalFormat)
            connectedFormat = canonicalFormat
            engine.mainMixerNode.outputVolume = volume
            engineConnected = true
            applyOutputDevice()
            startObservingDevices()
            engine.prepare()
            // Early, for the same echo-window reason as in recoverPlayback; a
            // failure here surfaces when the node starts.
            if !transport.isPausedish { try? engine.start() }
        }
    }

    /// Start the engine if it isn't running; a failure ends playback.
    private func startEngine() -> Bool {
        guard !engine.isRunning else { return true }
        do {
            #if os(iOS)
            try AudioSession.activate()
            #endif
            try engine.start()
            return true
        } catch {
            generation += 1
            hardReset()
            endActivity()
            emit(.failed("Audio engine failed to start: \(error.localizedDescription)"))
            emit(.stateChanged(.stopped))
            return false
        }
    }

    private func schedule(_ buffer: AVAudioPCMBuffer, serial: Int) {
        guard let index = spanIndex(serial) else { return }
        // ReplayGain: bake the span's normalization into the samples. The
        // engine has one shared player node (gapless spans share a timeline),
        // so per-track gain can't ride node volume — it must live in the
        // buffers themselves. Float32 in-place scale; no-op at unity.
        applyGain(spans[index].request.gain, to: buffer)
        spans[index].frameCount += AVAudioFramePosition(buffer.frameLength)

        if spans[index].committed {
            scheduleOnNode(buffer)
            startNodeIfReady()
        } else {
            held.append(buffer)
            commitIfDue()
        }
    }

    private func scheduleOnNode(_ buffer: AVAudioPCMBuffer) {
        ensureEngineReady(for: buffer.format)
        cumulativeFrames += AVAudioFramePosition(buffer.frameLength)
        outstandingBuffers += 1
        let gen = generation
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { await self?.bufferCompleted(gen: gen) }
        }
    }

    /// Hand the held follower to the node once the audio ahead of it runs
    /// low — late enough that queue edits rarely miss it, early enough that
    /// the seam can't. The buffer count covers streams with long buffers,
    /// whose completions are too sparse to catch the time threshold.
    private func commitIfDue() {
        guard let last = spans.last, !last.committed,
              cumulativeFrames - playedFrames <= commitFrames || outstandingBuffers <= 2 else { return }
        commit()
    }

    private func commit() {
        guard let last = spans.indices.last, !spans[last].committed else { return }
        spans[last].committed = true
        spans[last].startFrame = cumulativeFrames
        let buffers = held
        held = []
        buffers.forEach(scheduleOnNode)
        // One uncommitted follower at a time: its successor waits for this.
        if spans[last].decodeComplete { requestNext() }
    }

    private func applyGain(_ gain: Float, to buffer: AVAudioPCMBuffer) {
        guard gain != 1, let channels = buffer.floatChannelData else { return }
        var factor = gain
        let frames = vDSP_Length(buffer.frameLength)
        for channel in 0..<Int(buffer.format.channelCount) {
            vDSP_vsmul(channels[channel], 1, &factor, channels[channel], 1, frames)
        }
    }

    /// Pre-roll: start the node once enough audio is buffered to avoid
    /// underruns, or once a shorter track is all there.
    private func startNodeIfReady() {
        guard transport == .preroll(paused: false), let first = spans.first, cumulativeFrames > 0,
              cumulativeFrames >= prerollFrames || first.decodeComplete, startEngine() else { return }
        transport = .playing
        node.play()
        beginActivity()
        startPositionUpdates()
        emit(.stateChanged(.playing))
    }

    /// Ready to pre-buffer the successor of the last track.
    private func requestNext() {
        guard let last = spans.last else { return }
        supply = .awaitingNext
        emit(.wantNext(after: last.request.token))
    }

    private func decodeComplete(_ serial: Int) {
        guard let index = spanIndex(serial) else { return }
        spans[index].decodeComplete = true
        startNodeIfReady()
        if spans[index].committed { requestNext() } else { commitIfDue() }
    }

    /// Give up on the timeline: what's buffered plays out, nothing follows.
    private func cutShort() {
        failed = true
        supply = .exhausted
        commit()
        if let last = spans.indices.last { spans[last].decodeComplete = true }
        startNodeIfReady()
        finishIfDrained()
    }

    private func bufferCompleted(gen: Int) {
        guard gen == generation else { return }
        outstandingBuffers -= 1
        commitIfDue()
        signalDrain()
        guard outstandingBuffers <= 0 else { return }
        if supply == .exhausted {
            finishIfDrained()
        } else if transport.hasStarted {
            // Every scheduled buffer has finished playing but more audio is still
            // expected (decode/network hasn't kept up): the node will now render
            // silence until the next buffer arrives — an underrun heard as a
            // gap/crackle. Logged so the cause can be confirmed at runtime.
            Self.log.warning("audio underrun: player node starved (no buffers scheduled, more audio pending)")
        }
    }

    /// The end of the timeline, once everything on it has been heard.
    private func finishIfDrained() {
        guard transport != .idle, supply == .exhausted, outstandingBuffers <= 0, allDecodeComplete else { return }
        reportCrossings(upTo: cumulativeFrames)
        transport = .idle
        stopPositionUpdates()
        engine.pause()
        endActivity()
        if failed {
            emit(.stateChanged(.stopped))
        } else {
            if let duration = spans.last?.request.duration {
                emit(.position(time: duration, duration: duration))
            }
            emit(.ended)
        }
    }

    private var allDecodeComplete: Bool { spans.allSatisfy(\.decodeComplete) }

}

// MARK: - Seek, position & teardown

extension PlaybackService {
    func seek(to time: TimeInterval) {
        guard transport != .idle, let active = activeSpan() else { return }
        restart(active, at: time)
    }

    // MARK: - Position / boundary detection

    private func startPositionUpdates() {
        positionTask?.cancel()
        positionTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .milliseconds(200)) // ~5 Hz
            }
        }
    }

    private func stopPositionUpdates() {
        positionTask?.cancel()
        positionTask = nil
    }

    private func tick() {
        guard let sample = currentSampleTime() else { return }
        lastSample = max(lastSample, sample)
        reportCrossings(upTo: lastSample)
        guard let span = activeSpan() else { return }
        emit(.position(time: position(in: span), duration: span.request.duration))
    }

    /// Announce each track boundary crossed since the last report, in order —
    /// including into tracks too short (or too broken) to have been seen.
    private func reportCrossings(upTo sample: AVAudioFramePosition) {
        let reported = reportedSerial ?? .min
        for span in spans where span.serial > reported && span.committed && span.startFrame <= sample {
            reportedSerial = span.serial
            emit(.trackChanged(token: span.request.token))
        }
    }

    private func currentSampleTime() -> AVAudioFramePosition? {
        guard let nodeTime = node.lastRenderTime,
              let playerTime = node.playerTime(forNodeTime: nodeTime) else { return nil }
        return playerTime.sampleTime
    }

    /// How far into the timeline playback has progressed.
    private var playedFrames: AVAudioFramePosition { max(lastSample, currentSampleTime() ?? 0) }

    /// The span currently audible: the last one starting at/before the playhead.
    private func activeSpan() -> TrackSpan? {
        let sample = playedFrames
        return spans.last { $0.committed && $0.startFrame <= sample } ?? spans.first
    }

    /// The playhead's position within `span`'s track, in seconds.
    private func position(in span: TrackSpan) -> TimeInterval {
        let elapsed = Double(max(0, playedFrames - span.startFrame)) / canonicalFormat.sampleRate
        let position = span.request.seekBase + elapsed
        return span.request.duration > 0 ? min(position, span.request.duration) : position
    }

    // MARK: - Teardown / power

    private func hardReset() {
        decodeTask?.cancel(); decodeTask = nil
        stopPositionUpdates()
        node.stop()
        node.reset()
        spans.removeAll()
        held = []
        cumulativeFrames = 0
        outstandingBuffers = 0
        reportedSerial = nil
        lastSample = 0
        failed = false
        transport = .idle
        supply = .decoding
        // Cancellation can't interrupt a throttled loop's suspension — wake
        // it so it finds its span gone and exits.
        signalDrain()
        // Engine stays connected at the canonical format; node.reset() clears
        // the scheduled buffer queue.
    }

    private func beginActivity() {
        guard activity == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled],
            reason: "Playing audio")
    }

    private func endActivity() {
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    private func emit(_ event: PlaybackEvent) {
        continuation.yield(event)
    }
}
