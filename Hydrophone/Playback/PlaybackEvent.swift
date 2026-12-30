import Foundation

/// Events emitted by `PlaybackService` and consumed by `PlayerModel` on the
/// main actor.
enum PlaybackEvent: Sendable {
    case stateChanged(PlaybackState)
    case position(time: TimeInterval, duration: TimeInterval)
    /// Playback entered the track handed over with `token`.
    case trackChanged(token: Int)
    /// The service finished decoding the track handed over with this token and
    /// is ready to pre-buffer its successor. `PlayerModel` replies with `enqueueNext`/`enqueueNoMore`.
    case wantNext(after: Int)
    /// The final track finished with no successor.
    case ended
    /// Something to tell the user. Says nothing about the transport: buffered
    /// audio may still be playing, and a stop arrives as its own state change.
    case failed(String)
}
