import SwiftUI

/// Shuffle · previous / play / next · repeat, shared by all players.
struct TransportCluster: View {
    /// With shuffle and repeat.
    var hasModes = true
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 8) {
            if hasModes {
                toggle("shuffle", label: "Shuffle", active: player.shuffle) { player.shuffle.toggle() }
            }

            Button { player.previous() } label: { Label("Previous", systemImage: "backward.fill") }
                .buttonStyle(IconButtonStyle())

            Button { player.togglePlayPause() } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 14))
                    .foregroundStyle(.inkInverse)
                    .frame(width: 32, height: 32)
                    .background(.ink, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .overlay { BufferingRing().padding(-4) }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

            Button { player.next() } label: { Label("Next", systemImage: "forward.fill") }
                .buttonStyle(IconButtonStyle())

            if hasModes {
                toggle(player.repeatMode == .one ? "repeat.1" : "repeat", label: "Repeat",
                       active: player.repeatMode != .off) { player.cycleRepeat() }
            }
        }
        .disabled(player.currentTrack == nil)
    }

    private func toggle(_ symbol: String, label: String, active: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(label, systemImage: symbol) }
            .buttonStyle(IconButtonStyle(isOn: active))
            .help(label)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}
