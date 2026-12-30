#if os(macOS)
import CoreAudio
import Foundation
import Observation

/// Where Hydrophone plays: the devices there are and the one chosen. The
/// system's own output is never changed.
@MainActor
@Observable
final class OutputModel {
    struct System: Sendable {
        var devices: [AudioDevice] = []
        var defaultID: AudioDeviceID?
    }

    private var system = System()
    /// UID of the chosen device; empty follows the system default. The choice
    /// stays while the device is away, and playback returns to it.
    private(set) var selection: String
    /// Remembered, because a disconnected device has no name to look up.
    private var selectionName: String

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let apply: (String?) -> Void

    var devices: [AudioDevice] { system.devices }
    var defaultDevice: AudioDevice? { devices.first { $0.id == system.defaultID } }
    /// The one that plays: the default stands in for a chosen one that's away.
    var current: AudioDevice? { devices.first { $0.uid == selection } ?? defaultDevice }

    /// Name of the chosen device while it's disconnected.
    var missingName: String? {
        guard !selection.isEmpty, !devices.contains(where: { $0.uid == selection }) else { return nil }
        return selectionName.isEmpty ? "Selected device" : selectionName
    }

    /// `apply` routes playback to a UID (nil: the system default) and saves it.
    init(defaults: UserDefaults = .standard, apply: @escaping (String?) -> Void) {
        self.defaults = defaults
        self.apply = apply
        selection = defaults.string(forKey: "outputDeviceUID") ?? ""
        selectionName = defaults.string(forKey: "outputDeviceName") ?? ""
    }

    func select(_ uid: String) {
        guard uid != selection else { return }
        selection = uid
        if let name = devices.first(where: { $0.uid == uid })?.name {
            selectionName = name
            defaults.set(name, forKey: "outputDeviceName")
        }
        apply(uid.isEmpty ? nil : uid)
    }

    func update(_ system: System) { self.system = system }

    /// Keeps the list up to date for as long as the calling task runs.
    func watch() async {
        let changes = AsyncStream<Void>(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let observers = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice]
                .map { AudioSystemObserver($0) { continuation.yield() } }
            continuation.onTermination = { _ in _ = observers }
            continuation.yield()
        }
        for await _ in changes { update(await Self.readSystem()) }
    }

    /// Off the main actor: Core Audio can take a moment to answer.
    private nonisolated static func readSystem() async -> System {
        System(devices: AudioOutputDevices.all(), defaultID: AudioOutputDevices.defaultOutputID())
    }
}
#endif
