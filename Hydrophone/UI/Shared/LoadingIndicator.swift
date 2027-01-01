import SwiftUI

/// A spinner for a page that isn't there yet. It waits a moment itself: with a
/// quick server it would only flash.
struct LoadingIndicator: View {
    @State private var isSlow = false

    var body: some View {
        ProgressView()
            .opacity(isSlow ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(400))
                isSlow = true
            }
    }
}

/// Turns around the play button while the music is taking its time to arrive.
struct BufferingRing: View {
    var color: Color = .ink2
    var lineWidth: CGFloat = 2
    @Environment(PlayerModel.self) private var player
    @State private var isSlow = false

    private var isBuffering: Bool { player.state == .buffering }

    var body: some View {
        ZStack {
            if isBuffering, isSlow {
                TimelineView(.animation) { context in
                    Circle().trim(from: 0, to: 0.28)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate
                                .truncatingRemainder(dividingBy: 1) * 360))
                }
            }
        }
        .task(id: isBuffering) {
            isSlow = false
            guard isBuffering else { return }
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { isSlow = true }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
