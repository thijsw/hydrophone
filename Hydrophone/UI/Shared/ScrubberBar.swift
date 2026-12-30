import SwiftUI

/// Elapsed time, scrubber, total time. The scrub position is held locally while
/// dragging; the player seeks once on release.
struct ScrubberBar: View {
    /// The times below the scrubber, with what's left instead of the total.
    var isStacked = false
    @Environment(PlayerModel.self) private var player
    @State private var scrubValue: Double?

    private var position: Double { scrubValue ?? player.position }

    var body: some View {
        Group {
            if isStacked {
                VStack(spacing: 0) {
                    slider
                    HStack {
                        time(position, alignment: .leading)
                        Spacer()
                        time(max(player.duration - position, 0), prefix: "-", alignment: .trailing)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    time(position, alignment: .leading)
                    slider
                    time(player.duration, alignment: .trailing)
                }
            }
        }
        .disabled(player.currentTrack == nil)
    }

    private var slider: some View {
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
    }

    private func time(_ seconds: TimeInterval, prefix: String = "", alignment: Alignment) -> some View {
        Text(player.currentTrack == nil ? "–:––" : prefix + formatTime(seconds))
            .font(.geistMono(isStacked ? 13 : 11))
            // On the iPhone it's on a color, which takes more contrast.
            .foregroundStyle(isStacked ? .ink2 : .ink3)
            .fixedSize()
            .frame(minWidth: 34, alignment: alignment)
    }
}
