import SwiftUI

/// A playlist: a header like an album's, and its songs in the playlist's own
/// order (moving and removing them is in the songs' context menu).
struct PlaylistDetailView: View {
    let playlistID: String
    @Environment(LibraryModel.self) private var library
    @State private var state: LibraryModel.Load<Playlist> = .loading
    @State private var request: PlaylistRequest?

    /// The sidebar's entry, which knows about renaming and added songs first.
    private var listed: Playlist? { library.playlists.first { $0.id == playlistID } }
    private var loaded: Playlist? {
        if case let .loaded(playlist) = state { return playlist }
        return nil
    }
    private var name: String { listed?.name ?? loaded?.name ?? "Playlist" }

    var body: some View {
        Group {
            switch state {
            case .idle, .loading: ProgressView()
            case let .loaded(playlist): page(playlist)
            case let .failed(message):
                LoadFailedView(title: "Can’t Load Playlist", message: message) {
                    state = .loading
                    Task { await reload() }
                }
            }
        }
        .navigationTitle(name)
        .playlistDialogs($request)
        .task { await reload() }
        // Songs were added from elsewhere.
        .onChange(of: listed?.songCount) { _, count in
            guard let count, let loaded, count != loaded.entry?.count ?? 0 else { return }
            Task { await reload() }
        }
    }

    private func page(_ playlist: Playlist) -> some View {
        let tracks = playlist.entry ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CollectionHeader(coverArt: tracks.isEmpty ? nil : playlist.coverArt, title: name, tracks: tracks) {
                    Text("Playlist").font(.geist(14, .medium)).foregroundStyle(.ink)
                    if let owner = playlist.owner { Text("· \(owner)") }
                    if let changed = playlist.changed {
                        Text("· Updated \(changed.formatted(.relative(presentation: .named)))")
                    }
                } actions: {
                    Menu {
                        PlaylistMenuItems(playlist: listed ?? playlist, request: $request)
                    } label: {
                        Label("Playlist Options", systemImage: "ellipsis")
                    }
                    .menuStyle(.button)
                    .menuIndicator(.hidden)
                    .buttonStyle(IconButtonStyle())
                    .fixedSize()
                    .help("Playlist Options")
                }
                if let comment = playlist.comment, !comment.isEmpty {
                    Text(comment)
                        .font(.geist(13)).lineSpacing(3).foregroundStyle(.ink2)
                        .textSelection(.enabled)
                        .frame(maxWidth: 680, alignment: .leading)
                        .padding(.horizontal, 24).padding(.bottom, 20)
                }
                if tracks.isEmpty {
                    ContentUnavailableView("No Songs Yet", systemImage: "music.note.list",
                                           description: Text("Drag songs onto this playlist in the sidebar."))
                        .frame(maxWidth: .infinity).padding(.top, 40)
                } else {
                    TrackTableView(
                        tracks: tracks,
                        columns: [.title, .artist, .album, .genre, .quality, .time],
                        onRemoveFromPlaylist: { offsets in remove(offsets) },
                        onMovePlaylist: { offsets, destination in move(offsets, to: destination) },
                        fitsContent: true
                    )
                }
            }
            .padding(.bottom, 24)
        }
    }

    // MARK: - Edits

    private func reload() async {
        do throws(SubsonicError) {
            state = .loaded(try await library.playlist(id: playlistID))
        } catch {
            // What's shown already beats an error.
            if loaded == nil { state = .failed(error.userMessage) }
        }
    }

    /// Show the new order right away; the server's word follows.
    private func edit(_ change: (inout [Song]) -> Void, save: @escaping (Playlist) async -> Void) {
        guard var playlist = loaded, var songs = playlist.entry else { return }
        change(&songs)
        playlist.entry = songs
        state = .loaded(playlist)
        Task {
            await save(playlist)
            await reload()
        }
    }

    private func remove(_ offsets: IndexSet) {
        edit { $0.remove(atOffsets: offsets) } save: { _ in
            await library.removeFromPlaylist(id: playlistID, indexes: Array(offsets))
        }
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        edit { $0.move(fromOffsets: offsets, toOffset: destination) } save: { playlist in
            await library.reorderPlaylist(id: playlistID, name: name, songIds: (playlist.entry ?? []).map(\.id))
        }
    }
}
