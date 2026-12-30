import SwiftUI

/// A playlist and its songs, which can be added, moved and removed.
struct PlaylistView: View {
    /// As it was in the list this page was opened from.
    let listed: Playlist
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var state: LibraryModel.Load<Playlist> = .loading
    @State private var editMode = EditMode.inactive
    @State private var isAddingSongs = false
    @State private var isRenaming = false
    @State private var isDeleting = false
    @State private var newName = ""

    /// The library's entry knows about a new name first.
    private var name: String { library.playlists.first { $0.id == listed.id }?.name ?? listed.name }
    private var loaded: Playlist? {
        if case let .loaded(playlist) = state { playlist } else { nil }
    }
    private var songs: [Song] { loaded?.entry ?? [] }

    var body: some View {
        List {
            heading.plainRow()
            switch state {
            case .idle, .loading: ProgressView().frame(maxWidth: .infinity).padding(.top, 40).plainRow()
            case let .failed(message):
                LoadFailedView(title: "Can’t Load Playlist", message: message) {
                    state = .loading
                    Task { await reload() }
                }
                .plainRow()
            case .loaded where songs.isEmpty:
                ContentUnavailableView {
                    Label("No Songs Yet", systemImage: "music.note.list")
                } actions: {
                    Button("Add Songs") { isAddingSongs = true }.buttonStyle(PillButtonStyle())
                }
                .plainRow()
            case .loaded:
                // By position: a song can be in it twice.
                ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                    SongRow(song: song, subtitle: song.artist ?? "—") {
                        player.play(tracks: songs, startAt: index)
                    }
                    .plainRow()
                }
                .onMove(perform: move)
                .onDelete(perform: remove)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(.page)
        .environment(\.editMode, $editMode)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .sheet(isPresented: $isAddingSongs, onDismiss: { Task { await reload() } }, content: {
            AddSongsView(playlist: listed, name: name)
        })
        .alert("Rename Playlist", isPresented: $isRenaming) {
            TextField("Name", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                Task { await library.renamePlaylist(id: listed.id, to: name) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete Playlist", isPresented: $isDeleting) {
            Button("Delete", role: .destructive) {
                Task { await library.deletePlaylist(id: listed.id) }
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Delete “\(name)”? This cannot be undone.")
        }
        .task { await reload() }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                ArtworkView(coverArt: listed.coverArt, size: 132, cornerRadius: 10, title: name)
                VStack(alignment: .leading, spacing: 6) {
                    Text(name).font(.geist(28, .medium)).kerning(-0.5).foregroundStyle(.ink)
                        .lineLimit(3).minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    if let comment = listed.comment, !comment.isEmpty {
                        Text(comment).font(.geist(15)).foregroundStyle(.ink2).lineLimit(3)
                    }
                }
            }
            Text(songs.isEmpty ? songCount(listed.songCount ?? 0) : trackSummary(songs))
                .font(.geistMono(13)).foregroundStyle(.ink2)
            HStack(spacing: 10) { PlayShuffleButtons(tracks: songs, isWide: true) }
        }
        .padding(.top, 4).padding(.bottom, 12)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // The page says it already.
        ToolbarItem(placement: .principal) { Text("") }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if editMode.isEditing {
                Button("Done") { withAnimation { editMode = .inactive } }
            } else {
                Button("Add Songs", systemImage: "plus") { isAddingSongs = true }
                Menu("More", systemImage: "ellipsis") {
                    QueueMenuItems(songs: songs).disabled(songs.isEmpty)
                    Divider()
                    Button("Edit Songs", systemImage: "list.bullet") { withAnimation { editMode = .active } }
                        .disabled(songs.isEmpty)
                    Button("Rename…", systemImage: "pencil") {
                        newName = name
                        isRenaming = true
                    }
                    Button("Delete…", systemImage: "trash", role: .destructive) { isDeleting = true }
                }
            }
        }
    }

    // MARK: - Edits

    private func reload() async {
        do throws(SubsonicError) {
            state = .loaded(try await library.playlist(id: listed.id))
        } catch {
            // What's shown already beats an error.
            if loaded == nil, !Task.isCancelled { state = .failed(error.userMessage) }
        }
    }

    /// Show the change right away; the server's word follows.
    private func edit(_ change: (inout [Song]) -> Void, save: @escaping ([Song]) async -> Void) {
        guard var playlist = loaded else { return }
        var songs = songs
        change(&songs)
        playlist.entry = songs
        state = .loaded(playlist)
        Task {
            await save(songs)
            await reload()
        }
    }

    private func remove(_ offsets: IndexSet) {
        edit { $0.remove(atOffsets: offsets) } save: { _ in
            await library.removeFromPlaylist(id: listed.id, indexes: Array(offsets))
        }
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        edit { $0.move(fromOffsets: offsets, toOffset: destination) } save: { songs in
            await library.reorderPlaylist(id: listed.id, name: name, songIds: songs.map(\.id))
        }
    }
}

/// Finds songs and adds them to a playlist, one tap each.
private struct AddSongsView: View {
    let playlist: Playlist
    let name: String
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var added: Set<Song.ID> = []

    var body: some View {
        NavigationStack {
            Group {
                if query.isEmpty {
                    ContentUnavailableView("Find Songs", systemImage: "magnifyingglass",
                                           description: Text("Tap a song to add it to “\(name)”."))
                } else {
                    SearchLoader(query: query) { results in
                        List(results.songs) { row($0).plainRow() }
                            .listStyle(.plain)
                            .scrollContentBackground(.hidden)
                            .overlay {
                                if results.songs.isEmpty { ContentUnavailableView.search(text: query) }
                            }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.page)
            .navigationTitle("Add Songs")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Songs")
            .autocorrectionDisabled()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func row(_ song: Song) -> some View {
        let isAdded = added.contains(song.id)
        return Button {
            added.insert(song.id)
            Task { await library.addToPlaylist(id: playlist.id, songIds: [song.id]) }
        } label: {
            HStack(spacing: 12) {
                ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey, size: 44, cornerRadius: 5,
                            title: song.album ?? song.title)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.geist(16)).foregroundStyle(.ink)
                    Text(song.artistAndAlbum).font(.geist(13)).foregroundStyle(.ink2)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: isAdded ? "checkmark" : "plus.circle").font(.system(size: 20)).foregroundStyle(.tint)
            }
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isAdded)
        .accessibilityLabel(isAdded ? "\(song.title), added" : "Add \(song.title)")
    }
}
