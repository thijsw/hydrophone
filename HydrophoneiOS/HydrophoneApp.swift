import SwiftUI

@main
struct HydrophoneApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView().environment(app)
        }
    }
}

/// Owns the services and the models, and wires them together.
@MainActor
@Observable
final class AppModel {
    let player: PlayerModel
    let library: LibraryModel
    let connection: ConnectionModel

    init() {
        let credentials = launchCredentialStore()
        let client = SubsonicClient(credentials: credentials)
        connection = ConnectionModel(client: client, credentials: credentials)
        library = LibraryModel(client: client)
        player = PlayerModel(playback: PlaybackService(client: client), nowPlaying: NowPlayingCenter())
        connection.onAccountChange = { [library, player] in
            player.clearAll()
            library.reset()
        }
        ArtworkCache.shared.clientBox = ClientBox(client)
        ArtworkCache.shared.setServer(baseURL: credentials.load()?.baseURL)
    }
}
