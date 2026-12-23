import SwiftUI

/// What the main window shows: the library, or the way to it.
struct MainWindow: View {
    @Environment(ConnectionModel.self) private var connection

    var body: some View {
        Group {
            if connection.isSigningIn { SignInView() } else { RootView() }
        }
        .task { await connection.refresh() }
    }
}
