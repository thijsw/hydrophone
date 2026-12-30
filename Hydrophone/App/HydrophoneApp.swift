import SwiftUI

/// Application entry point. Defines the scenes (main window, Settings,
/// menu-bar Now Playing panel) and injects the shared observable models into
/// the SwiftUI environment so every window and the menu-bar panel observe the
/// same state.
@main
struct HydrophoneApp: App {
    /// Single source of truth for the whole app, owned for the process lifetime.
    @State private var app = AppModel()

    init() { SpaceBar.handOverToMenu() }

    var body: some Scene {
        // A single `Window` (not `WindowGroup`): the player is one shared
        // engine/queue, so multiple windows make no sense — and the system
        // lists the window in the Window menu, so it can be reopened after
        // closing (App Review guideline 4).
        Window("Hydrophone", id: "main") {
            FixedMinimum(width: 1000, height: 560) { MainWindow() }
                .environment(app)
                .environment(app.player)
                .environment(app.library)
                .environment(app.connection)
                .environment(app.mixes)
                .environment(app.navigator)
                .environment(app.output)
        }
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unified)
        .keyboardShortcut("0", modifiers: .command)
        .commands { HydrophoneCommands(app: app) }

        Window("Mini Player", id: MiniPlayer.windowID) {
            MiniPlayer()
                .environment(app)
                .environment(app.player)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.topTrailing)
        // Its own menu item could only open it: View → Show Mini Player toggles.
        .commandsRemoved()

        Settings {
            SettingsView()
                .environment(app.connection)
                .environment(app.output)
        }

        MenuBarExtra("Hydrophone", image: "MenuBarIcon") {
            MenuBarPanel()
                .environment(app)
                .environment(app.player)
        }
        .menuBarExtraStyle(.window)
    }
}
