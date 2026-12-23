import SwiftUI

/// In place of content the server didn't deliver: why, and another go.
struct LoadFailedView: View {
    let title: String
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: retry).buttonStyle(PillButtonStyle())
        }
    }
}
