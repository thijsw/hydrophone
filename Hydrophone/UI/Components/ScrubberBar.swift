import SwiftUI

/// Elapsed time, scrubber, total time. The scrub position is held locally while
/// dragging; the player seeks once on release.
struct ScrubberBar: View {
    @Environment(PlayerModel.self) private var player
    @State private var scrubValue: Double?

    private var position: Double { scrubValue ?? player.position }

    var body: some View {
        HStack(spacing: 10) {
            time(position, alignment: .leading)
            SlimSlider(
                value: Binding(get: { position }, set: { scrubValue = $0 }),
                range: 0...max(player.duration, 1),
                activeFill: .pulse,
                accessibilityValueText: "\(formatTime(position)) of \(formatTime(player.duration))"
            ) { editing in
                if !editing, let value = scrubValue {
                    player.seek(to: value)
                    scrubValue = nil
                }
            }
            .accessibilityLabel("Playback position")
            time(player.duration, alignment: .trailing)
        }
        .disabled(player.currentTrack == nil)
    }

    private func time(_ seconds: TimeInterval, alignment: Alignment) -> some View {
        Text(player.currentTrack == nil ? "–:––" : String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60))
            .font(.geistMono(11))
            .foregroundStyle(.ink3)
            .fixedSize()
            .frame(minWidth: 34, alignment: alignment)
    }
}
