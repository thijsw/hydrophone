import SwiftUI

/// Home, the library's sections and the playlists (create / rename / delete),
/// with the server at the bottom.
struct SidebarView: View {
    @Binding var selection: SidebarSelection?
    /// Called when the already-selected row is clicked again — RootView pops
    /// back to the section root (dismisses an open album).
    var onReselect: () -> Void = {}
    @Environment(LibraryModel.self) private var library
    /// Color of the open album, shining through the top.
    var tint: Color?
    @Environment(AppModel.self) private var app
    @Environment(\.openSettings) private var openSettings

    @State private var showNewPlaylist = false
    @State private var newName = ""
    @State private var request: PlaylistRequest?
    @State private var dropTargetID: String?

    /// Icons carry the accent; the selection stays neutral (`rowBackground`).
    private let iconColor = Color("AccentColor")

    var body: some View {
        VStack(spacing: 0) {
            // Keeps the list from sitting flush against the toolbar, where macOS 26 draws an
            // opaque band over the tint. The server isn't a `safeAreaInset` because rows show
            // through that there.
            Color.clear.frame(height: 1)
            List(selection: $selection) {
                libraryItem("Home", "house", .home)

                Section("Library") {
                    libraryItem("Albums", "square.stack", .albums)
                    libraryItem("Artists", "music.mic", .artists)
                    libraryItem("Songs", "music.note.list", .songs)
                    libraryItem("Starred", "star", .starred)
                }

                Section {
                    if library.playlists.isEmpty {
                        Text("No playlists")
                            .foregroundStyle(.secondary)
                            .font(.callout)
                    } else {
                        ForEach(library.playlists) { playlist in
                            playlistRow(playlist)
                        }
                    }
                } header: {
                    HStack {
                        Text("Playlists")
                        Spacer()
                        Button {
                            newName = ""
                            showNewPlaylist = true
                        } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(.plain)
                        .help("New Playlist")
                        .accessibilityLabel("New Playlist")
                    }
                }
            }
            .background(ListSelectionHighlightDisabler())
            .background(ListReselectMonitor(onReselect: onReselect))
            serverButton
        }
        .background(alignment: .top) {
            if let tint {
                LinearGradient(colors: [tint.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 252)
                    .ignoresSafeArea()
            }
        }
        .navigationSplitViewColumnWidth(min: 190, ideal: 212, max: 320)
        .task(id: library.epoch) {
            await library.loadPlaylistsIfNeeded()
        }
        // File → New Playlist (⌘N) routes here via AppModel.
        .onChange(of: app.newPlaylistRequests) {
            newName = ""
            showNewPlaylist = true
        }
        .alert("New Playlist", isPresented: $showNewPlaylist) {
            TextField("Name", text: $newName)
            Button("Create") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                Task {
                    if let created = await library.createPlaylist(name: name) {
                        selection = .playlist(id: created.id)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .playlistDialogs($request)
    }

    @ViewBuilder
    private func playlistRow(_ playlist: Playlist) -> some View {
        Text(playlist.name)
            .fontWeight(selection == .playlist(id: playlist.id) ? .medium : .regular)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Room for the drop: the full row, not just the height of the text.
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .dropDestination(for: DraggedTrack.self) { items, _ in
                // Multi-item drops arrive in no guaranteed order — the
                // source row index restores the on-screen order.
                let ids = items.sorted { $0.index < $1.index }.map(\.songId)
                guard !ids.isEmpty else { return false }
                let pid = playlist.id
                Task { await library.addToPlaylist(id: pid, songIds: ids) }
                return true
            } isTargeted: { targeted in
                if targeted {
                    dropTargetID = playlist.id
                } else if dropTargetID == playlist.id {
                    dropTargetID = nil
                }
            }
            .padding(.vertical, -6)
            .tag(SidebarSelection.playlist(id: playlist.id))
            .listRowBackground(rowBackground(selected: selection == .playlist(id: playlist.id),
                                             dropTarget: dropTargetID == playlist.id))
            .contextMenu {
                PlaylistMenuItems(playlist: playlist, request: $request)
            }
    }

    @ViewBuilder
    private func libraryItem(_ title: String, _ symbol: String, _ tag: SidebarSelection) -> some View {
        Label {
            Text(title).fontWeight(selection == tag ? .medium : .regular)
        } icon: {
            Image(systemName: symbol)
        }
        // Sidebar lists color Label icons through the item tint (a plain
        // foregroundStyle on the Image is overridden).
        .listItemTint(.fixed(iconColor))
        .tag(tag)
        .listRowBackground(rowBackground(selected: selection == tag, dropTarget: false))
    }

    /// The selection pill is drawn HERE (the system's is suppressed via
    /// `ListSelectionHighlightDisabler`) as a neutral fill, with the standard
    /// sidebar-pill insets rather than edge-to-edge.
    @ViewBuilder
    private func rowBackground(selected: Bool, dropTarget: Bool) -> some View {
        if dropTarget {
            pill(iconColor.opacity(0.25))
        } else if selected {
            pill(.primary.opacity(0.08))
        }
    }

    private func pill(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 1)
    }

    /// Which library this is; opens Settings.
    private var serverButton: some View {
        Button { openSettings() } label: {
            Label {
                Text(URL(string: app.connection.serverAddress)?.host() ?? "No Server").lineLimit(1)
            } icon: {
                Image(systemName: "server.rack").foregroundStyle(iconColor)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 18)
        .frame(height: 40)
        .help("Server Settings")
    }
}
