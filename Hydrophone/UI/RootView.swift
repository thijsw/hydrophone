import SwiftUI

/// The main window: the sidebar, and beside it the page with the queue next to
/// it and the player underneath.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(ConnectionModel.self) private var connection
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Navigator.self) private var navigator

    @State private var searchText = ""
    /// Programmatic focus for the search field (⌘F).
    @State private var searchPresented = false
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    /// Color of the open album's cover.
    @State private var tint: Color?
    @AppStorage(AppCommand.queueKey) private var showQueue = false
    /// User-resizable (via the grab strip on its leading edge).
    @AppStorage("queuePanelWidth") private var queueWidth = 296.0
    private static let queueWidthRange = 260.0...480.0
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(selection: Binding(
                get: { navigator.section },
                set: { if let section = $0 { open(section) } }
            ), onReselect: { open(navigator.section) }, tint: tint)
        } detail: {
            VStack(spacing: 0) {
                // This line keeps scrolling content from running up under the
                // transparent toolbar: scroll views only underlap a safe-area
                // edge they sit flush against, and without a NavigationStack
                // nothing would blur what pokes through.
                Rectangle().fill(navigator.album == nil ? .hairline : .clear).frame(height: 1)
                // The queue is a pane INSIDE the detail column, deliberately
                // NOT `.inspector`, which shoves the sidebar and the toolbar
                // around while it opens.
                HStack(spacing: 0) {
                    detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if queueVisible {
                        Rectangle().fill(.hairline).frame(width: 1)
                        QueuePanel()
                            .frame(width: queueWidth.clamped(to: Self.queueWidthRange))
                            .transition(.move(edge: .trailing))
                            .overlay(alignment: .leading) {
                                PanelResizeHandle(width: $queueWidth, range: Self.queueWidthRange)
                                    .offset(x: -5)
                            }
                    }
                }
                // Keyed on visibility only, so resizing stays live.
                .animation(.easeInOut(duration: 0.22), value: queueVisible)
                .clipped()
                PlayerBar(showQueue: $showQueue)
            }
            .background(alignment: .top) { pageBackground }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                ControlGroup {
                    Button { navigator.goBack() } label: { Label("Back", systemImage: "chevron.left") }
                        .disabled(!navigator.canGoBack)
                        .help("Back")
                    Button { navigator.goForward() } label: { Label("Forward", systemImage: "chevron.right") }
                        .disabled(!navigator.canGoForward)
                        .help("Forward")
                }
                .controlGroupStyle(.navigation)
            }
        }
        .searchable(text: $searchText, isPresented: $searchPresented,
                    placement: .toolbar, prompt: "Search library")
        // ⌘F focuses the search field — a hidden shortcut button, since
        // .searchable has no command-level focus hook.
        .background {
            Button("") { searchPresented = true }
                .keyboardShortcut("f", modifiers: .command)
                .hidden()
        }
        .overlay {
            if !isConnected { notConnectedOverlay }
        }
        .overlay { if app.isQuickSearching { quickSearch } }
        // Playback failures (undecodable stream, dead server mid-track) were
        // recorded but never shown; surface them once, dismissably.
        .alert("Can't Play Track", isPresented: Binding(
            get: { player.lastError != nil },
            set: { if !$0 { player.clearError() } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.lastError ?? "")
        }
        // Typing a query leaves the opened album; clearing it doesn't, as
        // "Show Album in Library" clears a search while opening the album.
        .onChange(of: searchText) { _, query in
            if !query.isEmpty, navigator.album != nil { navigator.closeAlbum() }
        }
        .task(id: navigator.album?.artworkKey) { await updateTint() }
        // The request to show the current album (menu, player bar) lives in
        // their own modifier — inlining them here pushed body past what the
        // type-checker resolves in reasonable time.
        .modifier(CurrentTrackCommands(searchText: $searchText))
        // Going elsewhere leaves the search; opening an album from it doesn't.
        .onChange(of: navigator.root) { searchText = "" }
        .task {
            await connection.refresh()
        }
        // Drive section loading here rather than from each detail view's own
        // `.task`: the detail root view didn't reliably run its `.task` on
        // initial launch, which left the first screen blank.
        // Also on a library reset, i.e. after connecting to another server.
        .task(id: "\(library.epoch)-\(navigator.section.rawValue)") {
            await load(navigator.section)
        }
    }

    private func load(_ section: SidebarSelection) async {
        switch section {
        case .home: await library.loadHomeIfNeeded()
        case .albums: await library.loadAlbumsIfNeeded()
        case .artists: await library.loadArtistsIfNeeded()
        case .songs: library.loadSongsIfNeeded()
        case .starred: await library.loadStarredIfNeeded()
        case .playlist: break
        }
    }

    private var isConnected: Bool {
        if case .connected = connection.state { return true }
        return connection.isConfigured
    }

    private var queueVisible: Bool { showQueue && player.hasNowPlayingContent }

    /// Going to a section also leaves the search.
    private func open(_ section: SidebarSelection) {
        searchText = ""
        navigator.open(section)
    }

    private func updateTint() async {
        guard let album = navigator.album else {
            withAnimation { tint = nil }
            return
        }
        let color = await ArtworkCache.shared.tint(of: album)
        if Task.isCancelled { return }
        withAnimation { tint = color.map { Color(nsColor: $0) } }
    }

    private var pageBackground: some View {
        ZStack(alignment: .top) {
            Color.page
            if let tint {
                LinearGradient(colors: [tint.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 330)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var detail: some View {
        // An opened album covers the current section or search.
        if let album = navigator.album {
            AlbumDetailView(album: album)
        } else if !searchText.isEmpty {
            SearchResultsView(query: searchText)
        } else {
            switch navigator.section {
            case .home: HomeView()
            case .albums: AlbumsView()
            case .artists: ArtistsView()
            case .songs: SongsView()
            case .starred: StarredView()
            case let .playlist(id): PlaylistDetailView(playlistID: id).id(id)
            }
        }
    }

    /// Handler for Show Album in Library (⇧⌘L / the player bar's cover). A
    /// separate modifier to keep RootView.body type-checkable.
    private struct CurrentTrackCommands: ViewModifier {
        @Binding var searchText: String
        @Environment(Navigator.self) private var navigator
        @Environment(AppModel.self) private var app
        @Environment(PlayerModel.self) private var player
        @Environment(LibraryModel.self) private var library

        func body(content: Content) -> some View {
            content
                .onChange(of: app.showCurrentAlbumRequests) {
                    guard let albumId = player.currentTrack?.albumId else { return }
                    Task {
                        if let album = await library.album(id: albumId) {
                            searchText = ""
                            navigator.openAlbum(album)
                        }
                    }
                }
        }
    }

    private var quickSearch: some View {
        ZStack(alignment: .top) {
            Button { app.isQuickSearching = false } label: {
                Color.black.opacity(0.25).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Quick Search")
            QuickSearchView(app: app) { app.isQuickSearching = false }
                .padding(.horizontal, 24).padding(.top, 72).padding(.bottom, 24)
        }
        .ignoresSafeArea()
    }

    private var notConnectedOverlay: some View {
        ContentUnavailableView {
            Label("Not Connected", systemImage: "antenna.radiowaves.left.and.right.slash")
        } description: {
            Text("Connect to your OpenSubsonic server to browse your library.")
        } actions: {
            Button("Open Settings…") { openSettings() }
                .buttonStyle(.borderedProminent)
        }
        .background(.background)
    }
}
