import SwiftUI

/// The Settings window, in the system's own style.
struct SettingsView: View {
    var body: some View {
        TabView {
            PlaybackSettingsView()
                .tabItem { Label("Playback", systemImage: "speaker.wave.2") }
            AccountSettingsView()
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
        .frame(width: 520)
    }
}

private struct AccountSettingsView: View {
    @Environment(ConnectionModel.self) private var connection
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            if connection.isConfigured, !connection.isSigningIn {
                account
            } else {
                Section {
                    LabeledContent("Not signed in") {
                        Button("Sign In…") { openWindow(id: "main") }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var account: some View {
        Section {
            LabeledContent("Server", value: connection.serverAddress)
            LabeledContent("Signed in", value: connection.authMethod == .apiKey
                ? "With an API key" : "As \(connection.username)")
            LabeledContent("Status") {
                switch connection.state {
                case .unconfigured, .connecting:
                    Text("Connecting…")
                case let .connected(info):
                    Text(["Connected to", info.type?.capitalized ?? "server", info.serverVersion]
                        .compactMap(\.self).joined(separator: " "))
                case let .failed(message):
                    VStack(alignment: .trailing) {
                        Text(message).multilineTextAlignment(.trailing)
                        Button("Try Again") { Task { await connection.refresh() } }
                    }
                }
            }
        } footer: {
            HStack {
                Spacer()
                Button("Change Account…") {
                    connection.changeAccount()
                    openWindow(id: "main")
                }
                Button("Sign Out") {
                    connection.signOut()
                    openWindow(id: "main")
                }
            }
        }
        Section("Library") {
            LabeledContent {
                Button("Scan Now") { Task { await connection.startLibraryScan() } }
                    .disabled(!connection.isConnected)
            } label: {
                Text("Look for new music")
                Text(connection.scanMessage ?? "The server goes through its music folders again")
            }
        }
    }
}

private struct PlaybackSettingsView: View {
    @Environment(ConnectionModel.self) private var connection
    @Environment(AppModel.self) private var app
    @State private var devices: [AudioDevice] = []
    @AppStorage("outputDeviceUID") private var outputDeviceUID = ""
    /// Remembered name of the chosen device, so it can be shown while the
    /// device is disconnected (the UID alone is unreadable).
    @AppStorage("outputDeviceName") private var outputDeviceName = ""
    /// Bit-perfect-style rate matching (PlaybackService reads the same key,
    /// defaulting to on).
    @AppStorage("matchDeviceSampleRate") private var matchSampleRate = true
    /// Scrobbling (PlayerModel reads the same key, defaulting to on).
    @AppStorage("scrobbleEnabled") private var scrobbleEnabled = true
    /// Volume normalization (PlayerModel+ReplayGain reads the same key).
    @AppStorage("replayGainMode") private var replayGainMode = ReplayGainMode.off.rawValue

    /// The chosen device is currently absent (e.g. Bluetooth disconnected).
    /// Audio falls back to the system default; the choice sticks so it re-pins
    /// when the device returns.
    private var selectionDisconnected: Bool {
        !outputDeviceUID.isEmpty && !devices.contains { $0.uid == outputDeviceUID }
    }

    var body: some View {
        @Bindable var connection = connection
        Form {
            Section("Output") {
                Picker("Output device", selection: $outputDeviceUID) {
                    Text("System Default").tag("")
                    ForEach(devices.filter { !$0.isAirPlay }) { device in
                        Text(device.name).tag(device.uid)
                    }
                    // AirPlay routes appear once the system is connected to
                    // them — Control Center owns discovery/connection, so an
                    // unconnected receiver has no audio device to list.
                    ForEach(devices.filter(\.isAirPlay)) { device in
                        Label(device.name, systemImage: "airplay.audio").tag(device.uid)
                    }
                    if selectionDisconnected {
                        Text("\(outputDeviceName.isEmpty ? "Selected device" : outputDeviceName) (disconnected)")
                            .tag(outputDeviceUID)
                    }
                }
                .onChange(of: outputDeviceUID) {
                    let uid = outputDeviceUID.isEmpty ? nil : outputDeviceUID
                    outputDeviceName = devices.first { $0.uid == outputDeviceUID }?.name ?? outputDeviceName
                    Task { await app.playback.setOutputDevice(uid: uid) }
                }
                if selectionDisconnected {
                    Text("Playing through the system default until it reconnects.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Toggle(isOn: $matchSampleRate) {
                    Text("Match sample rate")
                    Text("Switch the device to each file’s own rate, so nothing is resampled. " +
                         "Other sound may blip when the rate changes.")
                }
                Picker(selection: $replayGainMode) {
                    Text("Off").tag(ReplayGainMode.off.rawValue)
                    Text("Per Album").tag(ReplayGainMode.album.rawValue)
                    Text("Per Track").tag(ReplayGainMode.track.rawValue)
                } label: {
                    Text("ReplayGain")
                    Text("Evens out loudness, from the next song on. Adjusting volume means " +
                         "output is no longer bit-perfect.")
                }
            }
            Section("Streaming") {
                Picker("Quality", selection: $connection.streamFormat) {
                    Text("Original File").tag(String?.none)
                    Divider()
                    Text("Opus").tag(String?.some("opus"))
                    Text("AAC").tag(String?.some("aac"))
                    Text("MP3").tag(String?.some("mp3"))
                }
                if connection.streamFormat != nil {
                    Picker("Maximum bitrate", selection: $connection.transcodeMaxBitRate) {
                        ForEach([128, 192, 256, 320], id: \.self) { Text("\($0) kbps").tag($0) }
                    }
                }
            }
            Section("Server") {
                Toggle(isOn: $scrobbleEnabled) {
                    Text("Report plays to the server")
                    Text("Keeps play counts, recently played and connected scrobblers up to date")
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        // Enumerate now, then re-enumerate on every device-list change so the
        // picker tracks connects/disconnects live while the pane is open.
        .task {
            devices = AudioOutputDevices.all()
            let changes = AsyncStream<Void> { continuation in
                let observer = AudioDeviceListObserver { continuation.yield(()) }
                continuation.onTermination = { _ in _ = observer }
            }
            for await _ in changes {
                devices = AudioOutputDevices.all()
            }
        }
    }
}
