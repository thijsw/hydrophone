import SwiftUI

/// What can be done with a song.
struct SongMenu: View {
    let song: Song
    @Binding var isAddingPlaylist: Bool
    @Environment(LibraryModel.self) private var library
    /// No need to go to its album from there.
    var isOnAlbum = false
    /// Neither to queue it: it's the song that's playing.
    var isPlayer = false
    @Environment(MixModel.self) private var mixes
    @Environment(Router.self) private var router

    var body: some View {
        if !isPlayer { QueueMenuItems(songs: [song]) }
        Divider()
        let isStarred = library.isStarred(song)
        Button(isStarred ? "Unstar" : "Star", systemImage: isStarred ? "star.slash" : "star") {
            Task { await library.setStarred(!isStarred, songIds: [song.id]) }
        }
        AddToPlaylistMenu(songs: [song], isAddingPlaylist: $isAddingPlaylist)
        Divider()
        Button("Start Radio", systemImage: "dot.radiowaves.left.and.right") { mixes.startRadio(from: song) }
            .disabled(mixes.isPreparing)
        if !isOnAlbum, song.albumId != nil {
            Button("Show Album", systemImage: "square.stack") { router.showAlbum(of: song, in: library) }
        }
        if song.artistId != nil {
            Button("Show Artist", systemImage: "music.mic") { router.showArtist(of: song) }
        }
    }
}

struct QueueMenuItems: View {
    let songs: [Song]
    @Environment(PlayerModel.self) private var player

    var body: some View {
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { player.playNext(songs) }
        Button("Add to Queue", systemImage: "text.append") { player.enqueue(songs) }
    }
}

/// The playlists to add to. A new one needs a name: see `newPlaylistPrompt`.
struct AddToPlaylistMenu: View {
    let songs: [Song]
    @Binding var isAddingPlaylist: Bool
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Menu("Add to Playlist", systemImage: "text.badge.plus") {
            Button("New Playlist…", systemImage: "plus") { isAddingPlaylist = true }
            Divider()
            ForEach(library.playlists) { playlist in
                Button(playlist.name) {
                    Task { await library.addToPlaylist(id: playlist.id, songIds: songs.map(\.id)) }
                }
            }
        }
    }
}

extension View {
    /// Asks for a name and makes a playlist, with `songs` in it.
    func newPlaylistPrompt(isPresented: Binding<Bool>, songs: [Song] = []) -> some View {
        modifier(NewPlaylistPrompt(isPresented: isPresented, songs: songs))
    }
}

private struct NewPlaylistPrompt: ViewModifier {
    @Binding var isPresented: Bool
    let songs: [Song]
    @State private var name = ""
    @Environment(LibraryModel.self) private var library

    func body(content: Content) -> some View {
        content.alert("New Playlist", isPresented: $isPresented) {
            TextField("Name", text: $name)
            Button("Create") {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                self.name = ""
                guard !name.isEmpty else { return }
                Task { await library.createPlaylist(name: name, songIds: songs.map(\.id)) }
            }
            Button("Cancel", role: .cancel) { name = "" }
        }
    }
}
