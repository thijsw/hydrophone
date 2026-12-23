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
    /// Audio now goes to this output device.
    case outputChanged(name: String?)
    /// The final track finished with no successor.
    case ended
    /// Something to tell the user. Says nothing about the transport: buffered
    /// audio may still be playing, and a stop arrives as its own state change.
    case failed(String)
}

/// Server-side transcoding preferences, read from the same UserDefaults keys
/// the Settings UI (`ConnectionModel`) writes. The playback service reads these
/// at load time to decide the `stream` parameters.
struct TranscodePrefs: Sendable {
    var format: String?
    var maxBitRate: Int?

    static func current(_ defaults: UserDefaults = .standard) -> TranscodePrefs {
        guard defaults.bool(forKey: "transcodeEnabled") else {
            return TranscodePrefs(format: nil, maxBitRate: nil)
        }
        let format = defaults.string(forKey: "transcodeFormat") ?? "mp3"
        let bitrate = defaults.integer(forKey: "transcodeMaxBitRate")
        return TranscodePrefs(format: format, maxBitRate: bitrate == 0 ? 320 : bitrate)
    }
}
