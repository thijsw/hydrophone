import SwiftUI

/// The choice of output device, for Settings and the player bar.
struct OutputDevicePicker: View {
    var title = "Output device"
    @Environment(OutputModel.self) private var output

    private var systemDefault: String {
        output.defaultDevice.map { "System Default (\($0.name))" } ?? "System Default"
    }

    var body: some View {
        Picker(title, selection: Binding(get: { output.selection }, set: { output.select($0) })) {
            Label(systemDefault, systemImage: output.defaultDevice?.symbol ?? "hifispeaker").tag("")
            // An AirPlay receiver is only listed once the system is connected
            // to it: Control Center owns finding and connecting them.
            ForEach(output.devices) { Label($0.name, systemImage: $0.symbol).tag($0.uid) }
            if let missing = output.missingName {
                Label("\(missing) (disconnected)", systemImage: "hifispeaker").tag(output.selection)
            }
        }
        // Menus leave the symbols out by default.
        .labelStyle(.titleAndIcon)
    }
}

extension AudioDevice {
    var symbol: String {
        switch kind {
        case .builtIn where name.contains("MacBook"): "laptopcomputer"
        case .airPlay: "airplay.audio"
        case .bluetooth: "headphones"
        case .display: "display"
        case .builtIn, .other: "hifispeaker"
        }
    }
}
