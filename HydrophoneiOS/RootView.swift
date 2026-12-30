import SwiftUI

/// Sign in, pick an album, play it: just enough to try the playback engine on
/// iOS. The real interface replaces this.
struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.connection.isSigningIn {
            SignInView()
        } else {
            NavigationStack {
                AlbumList()
                    .navigationDestination(for: Album.self, destination: AlbumPage.init)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if app.player.hasNowPlayingContent { PlayerBar() }
            }
            .task { await app.connection.refresh() }
        }
    }
}

private struct SignInView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var connection = app.connection
        Form {
            Section("Server") {
                TextField("Address", text: $connection.serverAddress)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                TextField("Username", text: $connection.username)
                    .textContentType(.username)
                SecureField("Password", text: $connection.secret)
                    .textContentType(.password)
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            Section {
                Button("Sign In") { Task { await connection.signIn() } }
                    .disabled(connection.state == .connecting)
            } footer: {
                if case let .failed(message) = connection.state { Text(message) }
            }
        }
    }
}

private struct AlbumList: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List(app.library.albums) { album in
            NavigationLink(value: album) {
                VStack(alignment: .leading) {
                    Text(album.name)
                    Text(album.artist ?? "").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .onAppear {
                if album.id == app.library.albums.last?.id { Task { await app.library.loadMoreAlbums() } }
            }
        }
        .navigationTitle("Albums")
        .task { await app.library.loadAlbumsIfNeeded() }
    }
}

private struct AlbumPage: View {
    @Environment(AppModel.self) private var app
    let album: Album
    @State private var songs: [Song] = []

    var body: some View {
        List(songs) { song in
            Button {
                app.player.play(tracks: songs, startAt: songs.firstIndex { $0.id == song.id } ?? 0)
            } label: {
                HStack {
                    Text(song.title)
                    Spacer()
                    if app.player.currentTrack?.id == song.id { Image(systemName: "speaker.wave.2.fill") }
                }
            }
        }
        .navigationTitle(album.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { songs = await app.library.songs(forAlbum: album.id) }
    }
}

private struct PlayerBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let player = app.player
        VStack {
            Text(player.currentTrack?.title ?? "").lineLimit(1)
            if let error = player.lastError { Text(error).font(.footnote).foregroundStyle(.red) }
            HStack {
                Text(Duration.seconds(player.position), format: .time(pattern: .minuteSecond))
                ProgressView(value: min(player.position, player.duration), total: max(player.duration, 1))
                Text(Duration.seconds(player.duration), format: .time(pattern: .minuteSecond))
            }
            .font(.footnote.monospacedDigit())
            HStack(spacing: 40) {
                Button("Previous", systemImage: "backward.fill") { player.previous() }
                Button(player.isPlaying ? "Pause" : "Play",
                       systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.togglePlayPause() }
                    .font(.title)
                Button("Forward 30 Seconds", systemImage: "goforward.30") { player.seek(to: player.position + 30) }
                Button("Next", systemImage: "forward.fill") { player.next() }
            }
            .labelStyle(.iconOnly)
        }
        .padding()
        .background(.bar)
    }
}
