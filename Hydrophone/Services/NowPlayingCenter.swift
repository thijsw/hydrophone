import Foundation
import MediaPlayer
import AppKit

/// Bridges `PlayerModel` to the system Now Playing center and remote command
/// center: publishes metadata/artwork/elapsed time, and routes media keys /
/// Control Center transport back into the app. The single writer to
/// `MPNowPlayingInfoCenter`. See docs/06-system-integration.md.
@MainActor
final class NowPlayingCenter {
    // Intent callbacks, set by PlayerModel.
    var onPlay: (() -> Void)?
    var onPause: (() -> Void)?
    var onTogglePlayPause: (() -> Void)?
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    var onSeek: ((TimeInterval) -> Void)?

    private let infoCenter = MPNowPlayingInfoCenter.default()
    /// What the system was last told, and when. It extrapolates elapsed time
    /// from the rate by itself, so only deviations are worth publishing.
    private struct Published {
        let position, duration: TimeInterval, state: PlaybackState
        var date = Date.now
    }
    private var published: Published?

    init() {
        configureCommands()
    }

    private func configureCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.addTarget { [weak self] _ in
            self?.onPlay?(); return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.onPause?(); return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.onTogglePlayPause?(); return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.onNext?(); return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.onPrevious?(); return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.onSeek?(event.positionTime)
            return .success
        }

        // Explicitly mark which transport the keyboard media keys / Control
        // Center drive, so the system never offers a control we don't handle.
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand,
                        center.nextTrackCommand, center.previousTrackCommand] {
            command.isEnabled = true
        }
        center.changePlaybackPositionCommand.isEnabled = true
        for command in [center.ratingCommand, center.likeCommand, center.dislikeCommand,
                        center.skipForwardCommand, center.skipBackwardCommand,
                        center.seekForwardCommand, center.seekBackwardCommand,
                        center.changeRepeatModeCommand, center.changeShuffleModeCommand] {
            command.isEnabled = false
        }
    }

    /// Update the static metadata + transport state for the current track.
    func update(track: Song?, state: PlaybackState, position: TimeInterval, duration: TimeInterval) {
        guard let track else {
            infoCenter.nowPlayingInfo = nil
            infoCenter.playbackState = .stopped
            return
        }
        var info = infoCenter.nowPlayingInfo ?? [:]
        info[MPMediaItemPropertyTitle] = track.title
        info[MPMediaItemPropertyArtist] = track.artist ?? ""
        info[MPMediaItemPropertyAlbumTitle] = track.album ?? ""
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        info[MPNowPlayingInfoPropertyPlaybackRate] = state == .playing ? 1.0 : 0.0
        infoCenter.nowPlayingInfo = info
        infoCenter.playbackState = mpPlaybackState(state)
        published = Published(position: position, duration: duration, state: state)
    }

    /// Whether the system's own extrapolation no longer matches.
    private func needsUpdate(position: TimeInterval, duration: TimeInterval, state: PlaybackState) -> Bool {
        guard let published, published.duration == duration, published.state == state else { return true }
        let elapsed = state == .playing ? Date.now.timeIntervalSince(published.date) : 0
        return abs(published.position + elapsed - position) > 1
    }

    /// Correct the elapsed time if it drifted. Called ~5×/s on the position
    /// tick, but almost never has to cross into the system's media daemon.
    func updateProgress(position: TimeInterval, duration: TimeInterval, state: PlaybackState) {
        guard needsUpdate(position: position, duration: duration, state: state),
              var info = infoCenter.nowPlayingInfo else { return }
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = position
        info[MPMediaItemPropertyPlaybackDuration] = duration
        info[MPNowPlayingInfoPropertyPlaybackRate] = state == .playing ? 1.0 : 0.0
        infoCenter.nowPlayingInfo = info
        infoCenter.playbackState = mpPlaybackState(state)
        published = Published(position: position, duration: duration, state: state)
    }

    func updateArtwork(_ image: NSImage?) {
        guard var info = infoCenter.nowPlayingInfo else { return }
        guard let image else {
            // Don't leave the previous track's cover up.
            info[MPMediaItemPropertyArtwork] = nil
            infoCenter.nowPlayingInfo = info
            return
        }
        // MediaPlayer invokes this request handler on a background queue, so it
        // must not inherit this @MainActor isolation — otherwise the Swift
        // runtime's executor check traps (SIGTRAP) when it runs off-main. @Sendable
        // breaks the actor inheritance so it's safe to call off the main thread.
        let artwork = MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
        info[MPMediaItemPropertyArtwork] = artwork
        infoCenter.nowPlayingInfo = info
    }

    private func mpPlaybackState(_ state: PlaybackState) -> MPNowPlayingPlaybackState {
        switch state {
        case .playing: return .playing
        case .paused: return .paused
        case .buffering: return .playing
        case .stopped: return .stopped
        }
    }
}
