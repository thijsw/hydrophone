import SwiftUI

@main
struct HydrophoneApp: App {
    /// CarPlay connects without going through the window, so the session
    /// belongs to the app rather than to a view.
    static let session = Session()

    init() {
        // Titles in the page's typeface; there is no SwiftUI way to set it.
        let bar = UINavigationBar.appearance()
        bar.largeTitleTextAttributes = [.font: UIFont.geist(32), .foregroundColor: Palette.ink]
        bar.titleTextAttributes = [.font: UIFont.geist(17), .foregroundColor: Palette.ink]
        MobileData.startWatching()
        Task { await Self.session.connection.refresh() }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if Self.session.connection.isSigningIn { SignInView() } else { RootView() }
            }
            .environment(Self.session.player)
            .environment(Self.session.library)
            .environment(Self.session.connection)
            .environment(Self.session.mixes)
        }
    }
}

private extension UIFont {
    static func geist(_ size: CGFloat) -> UIFont {
        UIFont(name: "Geist-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium)
    }
}
