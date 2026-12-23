import SwiftUI

/// Menu-bar commands and standard keyboard shortcuts. Playback controls are
/// reachable from the Controls menu, not buried behind buttons.
struct HydrophoneCommands: Commands {
    let app: AppModel
    @AppStorage(AppCommand.queueKey) private var showQueue = false
    @Environment(\.openWindow) private var openWindow
    private var toggleMiniPlayer = ToggleMiniPlayer()

    init(app: AppModel) { self.app = app }

    var body: some Commands {
        // ⌘N creates a playlist, like Music/iTunes (replaces New Window).
        CommandGroup(replacing: .newItem) {
            button(.newPlaylist)

            Divider()

            button(.updateLibrary)
        }

        CommandGroup(after: .textEditing) {
            Button("Quick Search…") {
                // The window may be closed.
                openWindow(id: "main")
                app.isQuickSearching.toggle()
            }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(!app.connection.isConnected)
        }

        CommandGroup(after: .sidebar) {
            Button("Back") { app.navigator.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!app.navigator.canGoBack)
            Button("Forward") { app.navigator.goForward() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(!app.navigator.canGoForward)
            Divider()
            Toggle("Show Queue", isOn: $showQueue)
                .keyboardShortcut(AppCommand.toggleQueue.shortcut)
                .disabled(!AppCommand.toggleQueue.isEnabled(in: app))
            Toggle("Show Mini Player", isOn: Binding(
                get: { app.isMiniPlayerOpen },
                set: { _ in toggleMiniPlayer(in: app) }
            ))
            .keyboardShortcut("m", modifiers: [.command, .shift])
            Divider()
        }

        CommandMenu("Controls") {
            button(.playPause)
            button(.next)
            button(.previous)

            Divider()

            Button("Increase Volume") { app.player.volume = min(1, app.player.volume + 0.1) }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button("Decrease Volume") { app.player.volume = max(0, app.player.volume - 0.1) }
                .keyboardShortcut(.downArrow, modifiers: .command)

            Divider()

            button(.star)
            button(.showAlbum)

            Divider()

            Picker("Repeat", selection: Binding(
                get: { app.player.repeatMode },
                set: { app.player.repeatMode = $0 }
            )) {
                Text("Off").tag(RepeatMode.off)
                Text("All").tag(RepeatMode.all)
                Text("One").tag(RepeatMode.one)
            }

            Toggle("Shuffle", isOn: Binding(
                get: { app.player.shuffle },
                set: { app.player.shuffle = $0 }
            ))

            button(.shuffleLibrary)
            button(.shuffleAlbums)
        }
    }

    private func button(_ command: AppCommand) -> some View {
        Button(command.title(in: app)) { command.run(in: app) }
            .keyboardShortcut(command.shortcut)
            .disabled(!command.isEnabled(in: app))
    }
}
