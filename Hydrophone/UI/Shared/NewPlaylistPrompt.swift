import SwiftUI

extension View {
    /// Asks for a name and makes a playlist, with `songs` in it.
    func newPlaylistPrompt(_ title: String = "New Playlist", isPresented: Binding<Bool>, songs: [Song] = [],
                           onCreate: @escaping (Playlist) -> Void = { _ in }) -> some View {
        modifier(NewPlaylistPrompt(title: title, isPresented: isPresented, songs: songs, onCreate: onCreate))
    }
}

private struct NewPlaylistPrompt: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let songs: [Song]
    let onCreate: (Playlist) -> Void
    @State private var name = ""
    @Environment(LibraryModel.self) private var library

    func body(content: Content) -> some View {
        content.alert(title, isPresented: $isPresented) {
            TextField("Name", text: $name)
            Button("Create") {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                self.name = ""
                guard !name.isEmpty else { return }
                Task {
                    let created = await library.createPlaylist(name: name, songIds: songs.map(\.id))
                    if let created { onCreate(created) }
                }
            }
            Button("Cancel", role: .cancel) { name = "" }
        }
    }
}
