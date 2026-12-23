import SwiftUI

/// What the user asked to do with a playlist, waiting for a name or a yes.
struct PlaylistRequest {
    enum Action { case rename, delete }
    let action: Action
    let playlist: Playlist
}

/// Menu items that ask to rename or delete a playlist.
struct PlaylistMenuItems: View {
    let playlist: Playlist
    @Binding var request: PlaylistRequest?

    var body: some View {
        Button("Rename…") { request = PlaylistRequest(action: .rename, playlist: playlist) }
        Button("Delete…", role: .destructive) { request = PlaylistRequest(action: .delete, playlist: playlist) }
    }
}

extension View {
    /// Handles what `PlaylistMenuItems` asks for.
    func playlistDialogs(_ request: Binding<PlaylistRequest?>) -> some View {
        modifier(PlaylistDialogs(request: request))
    }
}

private struct PlaylistDialogs: ViewModifier {
    @Binding var request: PlaylistRequest?
    @State private var name = ""
    @Environment(LibraryModel.self) private var library
    @Environment(Navigator.self) private var navigator

    func body(content: Content) -> some View {
        content
            .onChange(of: request?.playlist.id) { name = request?.playlist.name ?? "" }
            .alert("Rename Playlist", isPresented: isAsking(.rename), presenting: request?.playlist) { playlist in
                TextField("Name", text: $name)
                Button("Save") {
                    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    Task { await library.renamePlaylist(id: playlist.id, to: name) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Delete Playlist", isPresented: isAsking(.delete), presenting: request?.playlist) { playlist in
                Button("Delete", role: .destructive) {
                    Task { await library.deletePlaylist(id: playlist.id) }
                    navigator.forget(.playlist(id: playlist.id))
                }
                Button("Cancel", role: .cancel) {}
            } message: { playlist in
                Text("Delete “\(playlist.name)”? This cannot be undone.")
            }
    }

    private func isAsking(_ action: PlaylistRequest.Action) -> Binding<Bool> {
        Binding(get: { request?.action == action }, set: { if !$0 { request = nil } })
    }
}
