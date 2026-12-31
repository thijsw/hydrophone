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
    @Environment(OutputModel.self) private var output
    /// Bit-perfect-style rate matching (PlaybackService reads the same key,
    /// defaulting to on).
    @AppStorage("matchDeviceSampleRate") private var matchSampleRate = true
    /// Scrobbling (PlayerModel reads the same key, defaulting to on).
    @AppStorage("scrobbleEnabled") private var scrobbleEnabled = true
    /// Volume normalization (PlayerModel+ReplayGain reads the same key).
    @AppStorage("replayGainMode") private var replayGainMode = ReplayGainMode.off
    // What the server sends (TranscodePrefs reads the same keys).
    @AppStorage("transcodeEnabled") private var isTranscoding = false
    @AppStorage("transcodeFormat") private var transcodeFormat = "mp3"
    @AppStorage("transcodeMaxBitRate") private var maxBitRate = 320

    /// A format to convert to, or nil for the original file.
    private var streamFormat: Binding<String?> {
        Binding(get: { isTranscoding ? transcodeFormat : nil }, set: { format in
            isTranscoding = format != nil
            if let format { transcodeFormat = format }
        })
    }

    var body: some View {
        Form {
            Section("Output") {
                OutputDevicePicker()
                if output.missingName != nil {
                    Text("Playing through the system default until it reconnects.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Toggle(isOn: $matchSampleRate) {
                    Text("Match sample rate")
                    Text("Switch the device to each file’s own rate, so nothing is resampled. " +
                         "Other sound may blip when the rate changes.")
                }
                Picker(selection: $replayGainMode) {
                    Text("Off").tag(ReplayGainMode.off)
                    Text("Per Album").tag(ReplayGainMode.album)
                    Text("Per Track").tag(ReplayGainMode.track)
                } label: {
                    Text("ReplayGain")
                    Text("Evens out loudness, from the next song on. Adjusting volume means " +
                         "output is no longer bit-perfect.")
                }
            }
            Section("Streaming") {
                Picker("Quality", selection: streamFormat) {
                    Text("Original File").tag(String?.none)
                    Divider()
                    Text("Opus").tag(String?.some("opus"))
                    Text("AAC").tag(String?.some("aac"))
                    Text("MP3").tag(String?.some("mp3"))
                }
                if isTranscoding {
                    Picker("Maximum bitrate", selection: $maxBitRate) {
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
    }
}
