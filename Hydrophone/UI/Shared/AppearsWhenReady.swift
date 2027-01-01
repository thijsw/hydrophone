import SwiftUI

extension View {
    /// Shows this once it is ready, so it doesn't build up in steps. A slow
    /// server doesn't hold it up for long: after 0.4 s it shows what there is.
    func appears(when isReady: Bool) -> some View { modifier(AppearsWhenReady(isReady: isReady)) }
}

private struct AppearsWhenReady: ViewModifier {
    let isReady: Bool
    @State private var hasWaited = false

    func body(content: Content) -> some View {
        content
            // Only the fade: what arrived doesn't slide into place.
            .animation(.easeOut(duration: 0.12)) { $0.opacity(isReady || hasWaited ? 1 : 0) }
            .task {
                try? await Task.sleep(for: .milliseconds(400))
                hasWaited = true
            }
    }
}
