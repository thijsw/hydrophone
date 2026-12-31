import SwiftUI

/// Where the sound goes, and the system's list to change that.
struct OutputButton: View {
    @State private var output = AudioOutput()

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "airplayaudio").font(.system(size: 19))
            Text(output.name).font(.geist(14)).lineLimit(1)
        }
        .foregroundStyle(.ink2)
        .padding(.horizontal, 12)
        .frame(height: 44)
        .overlay { RoutePicker() }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Output: \(output.name)")
    }
}
