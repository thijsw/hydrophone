import Foundation
import Testing
@testable import Hydrophone

/// Serialized: they share a defaults suite.
@MainActor @Suite(.serialized)
struct OutputModelTests {
    private let mac = AudioDevice(id: 1, uid: "mac", name: "MacBook Pro Speakers", kind: .builtIn)
    private let hifi = AudioDevice(id: 2, uid: "hifi", name: "USB hi-fi", kind: .other)
    private let defaults: UserDefaults

    init() throws {
        let suite = "OutputModelTests"
        defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    @Test func followsTheSystemDefaultUntilOneIsChosen() {
        var applied: [String?] = []
        let output = OutputModel(defaults: defaults) { applied.append($0) }
        output.update(.init(devices: [mac, hifi], defaultID: 1))
        #expect(output.current == mac)

        output.select("hifi")
        output.select("hifi")
        #expect(output.current == hifi)
        output.select("")
        #expect(output.current == mac)
        #expect(applied == ["hifi", nil])
    }

    @Test func aDisconnectedChoiceIsRememberedByName() {
        defaults.set("hifi", forKey: "outputDeviceUID")
        defaults.set("USB hi-fi", forKey: "outputDeviceName")
        let output = OutputModel(defaults: defaults) { _ in }
        output.update(.init(devices: [mac], defaultID: 1))
        #expect(output.current == mac)
        #expect(output.missingName == "USB hi-fi")

        output.update(.init(devices: [mac, hifi], defaultID: 1))
        #expect(output.current == hifi)
        #expect(output.missingName == nil)
    }

    @Test func muteGoesBackToTheVolumeBefore() {
        let player = PlayerModel(playback: nil)
        player.volume = 0.6
        player.toggleMute()
        #expect(player.volume == 0)
        player.toggleMute()
        #expect(player.volume == 0.6)

        // Dragged to zero: an earlier volume doesn't come back.
        player.toggleMute()
        player.volume = 0.1
        player.volume = 0
        player.toggleMute()
        #expect(player.volume == 0.3)
    }
}
