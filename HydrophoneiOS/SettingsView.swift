import SwiftUI

struct SettingsView: View {
    @Environment(ConnectionModel.self) private var connection
    @Environment(\.dismiss) private var dismiss
    /// PlayerModel reads both by the same keys.
    @AppStorage("scrobbleEnabled") private var scrobbleEnabled = true
    @AppStorage("replayGainMode") private var replayGainMode = ReplayGainMode.off
    @State private var isSigningOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    QualityPicker(title: "Wi-Fi", network: .regular)
                    QualityPicker(title: "Mobile Data", network: .mobile)
                } header: {
                    Text("Streaming Quality")
                } footer: {
                    Text("Lower quality uses less data. Your server converts the music. Applies from the next song.")
                }
                Section {
                    Picker("ReplayGain", selection: $replayGainMode) {
                        Text("Off").tag(ReplayGainMode.off)
                        Text("Per Album").tag(ReplayGainMode.album)
                        Text("Per Track").tag(ReplayGainMode.track)
                    }
                    Toggle("Report Plays to the Server", isOn: $scrobbleEnabled)
                } header: {
                    Text("Playback")
                } footer: {
                    Text("ReplayGain evens out loudness. Reported plays keep play counts up to date.")
                }
                server
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var server: some View {
        Section {
            LabeledContent("Address", value: connection.serverAddress)
            if connection.authMethod == .tokenSalt { LabeledContent("Username", value: connection.username) }
            LabeledContent("Status") {
                switch connection.state {
                case .unconfigured, .connecting: Text("Connecting…")
                case let .connected(info):
                    Text([info.type?.capitalized ?? "Connected", info.serverVersion]
                        .compactMap(\.self).joined(separator: " "))
                case let .failed(message): Text(message)
                }
            }
            if case .failed = connection.state {
                Button("Try Again") { Task { await connection.refresh() } }
            }
            Button("Look for New Music") { Task { await connection.startLibraryScan() } }
                .disabled(!connection.isConnected)
            Button("Change Account…") { connection.changeAccount() }
            Button("Sign Out", role: .destructive) { isSigningOut = true }
                .confirmationDialog("Sign out of this server?", isPresented: $isSigningOut, titleVisibility: .visible) {
                    Button("Sign Out", role: .destructive) { connection.signOut() }
                }
        } header: {
            Text("Server")
        } footer: {
            if let message = connection.scanMessage { Text(message) }
        }
    }
}

/// What to stream over one kind of connection.
private struct QualityPicker: View {
    let title: String
    let network: TranscodePrefs.Network
    @State private var chosen: TranscodePrefs

    init(title: String, network: TranscodePrefs.Network) {
        self.title = title
        self.network = network
        _chosen = State(initialValue: .current(on: network))
    }

    private static let choices = [
        TranscodePrefs(),
        TranscodePrefs(format: "opus", maxBitRate: 192), TranscodePrefs(format: "opus", maxBitRate: 128),
        TranscodePrefs(format: "aac", maxBitRate: 256), TranscodePrefs(format: "mp3", maxBitRate: 320),
        TranscodePrefs(format: "mp3", maxBitRate: 192)
    ]

    var body: some View {
        Picker(title, selection: $chosen) {
            ForEach(Self.choices, id: \.self) { Text(name(of: $0)).tag($0) }
        }
        .onChange(of: chosen) { chosen.save(for: network) }
    }

    private func name(of quality: TranscodePrefs) -> String {
        guard let format = quality.format, let rate = quality.maxBitRate else { return "Original File" }
        return "\(format == "opus" ? "Opus" : format.uppercased()) \(rate) kbps"
    }
}
