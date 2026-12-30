#if os(iOS)
import AVFoundation

/// The app's share of the device's audio: says that it plays music (so it goes
/// on with the screen locked and the ringer off), and reports when the system
/// takes the audio away.
final class AudioSession: Sendable {
    enum Event: Sendable {
        /// A call or another app has the audio.
        case interrupted
        /// It's free again; `resume` when the system thinks music should go on.
        case available(resume: Bool)
        /// The headphones were unplugged or switched off.
        case outputLost
    }

    private let observers: [NotificationObserver]

    init(onEvent: @escaping @Sendable (Event) -> Void) {
        observers = [
            NotificationObserver(AVAudioSession.interruptionNotification) { note in
                switch note.value(AVAudioSessionInterruptionTypeKey).flatMap(AVAudioSession.InterruptionType.init) {
                case .began: onEvent(.interrupted)
                case .ended:
                    let options = note.value(AVAudioSessionInterruptionOptionKey) ?? 0
                    onEvent(.available(resume: AVAudioSession.InterruptionOptions(rawValue: options)
                        .contains(.shouldResume)))
                default: break
                }
            },
            NotificationObserver(AVAudioSession.routeChangeNotification) { note in
                let reason = note.value(AVAudioSessionRouteChangeReasonKey)
                    .flatMap(AVAudioSession.RouteChangeReason.init)
                if reason == .oldDeviceUnavailable { onEvent(.outputLost) }
            }
        ]
    }

    /// Needed before the engine starts, and again after an interruption.
    static func activate() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try session.setActive(true)
    }
}

/// Observes for as long as it exists.
private final class NotificationObserver: @unchecked Sendable {
    private let token: any NSObjectProtocol

    init(_ name: Notification.Name, handler: @escaping @Sendable (Notification) -> Void) {
        token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil, using: handler)
    }

    deinit { NotificationCenter.default.removeObserver(token) }
}

private extension Notification {
    func value(_ key: String) -> UInt? { userInfo?[key] as? UInt }
}
#endif
