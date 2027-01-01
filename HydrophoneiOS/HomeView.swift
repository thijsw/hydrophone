import SwiftUI

/// A way back into the music, then albums to go on with.
struct HomeView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var isShowingSettings = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                switch library.homeState {
                case .loading where library.homeNewest.isEmpty, .idle:
                    LoadingIndicator().frame(maxWidth: .infinity).padding(.top, 120)
                case let .failed(message):
                    LoadFailedView(title: "Can’t Load Home", message: message) {
                        Task { await library.reloadHome() }
                    }
                case .loaded where library.homeNewest.isEmpty:
                    ContentUnavailableView("Nothing Here Yet", systemImage: "house",
                                           description: Text("Albums appear here as your library grows."))
                default: sections
                }
            }
            .pageMargins().padding(.top, 4).padding(.bottom, 24)
        }
        .background(.page)
        .navigationTitle(HomeResumeCard.greeting())
        .toolbar {
            Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
        }
        .sheet(isPresented: $isShowingSettings) { SettingsView() }
        .refreshable { await library.reloadHome() }
        .task(id: library.epoch) { await library.loadHomeIfNeeded() }
        // Back after a while: there may be something new.
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await library.loadHomeIfNeeded() } }
        }
    }

    @ViewBuilder private var sections: some View {
        HomeResumeCard(openCurrent: {
            if let song = player.currentTrack { router.showAlbum(of: song, in: library) }
        }, openAlbum: { router.show($0) })
        if !library.homeRecent.isEmpty { shelf("Keep Listening", library.homeRecent, width: 140) }
        shelf("Recently Added", library.homeNewest, width: 200)
        if !library.homeFrequent.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle("Most Played")
                ForEach(library.homeFrequent.prefix(6)) { album in
                    NavigationLink(value: album) { row(album) }.buttonStyle(.plain)
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12).inset(by: -8))
                        .contextMenu { AlbumMenuItems(album: album) { router.show($0) } }
                }
            }
        }
        if !library.homeRandom.isEmpty {
            Shelf(title: "Something Else") {
                Button("New Random Picks", systemImage: "arrow.clockwise") {
                    Task { await library.rerollRandomAlbums() }
                }
                .buttonStyle(SymbolButtonStyle(alignment: .trailing))
                .foregroundStyle(.tint)
                .padding(.vertical, -8)
            } content: {
                tiles(library.homeRandom, width: 140)
            }
        }
    }

    private func shelf(_ title: String, _ albums: [Album], width: CGFloat) -> some View {
        Shelf(title: title) { tiles(albums, width: width) }
    }

    private func tiles(_ albums: [Album], width: CGFloat) -> some View {
        ForEach(albums) { AlbumTile(album: $0, subtitle: $0.artist ?? "—").frame(width: width) }
    }

    private func row(_ album: Album) -> some View {
        HStack(spacing: 12) {
            ArtworkView(album: album, size: 44, cornerRadius: 5)
            VStack(alignment: .leading, spacing: 1) {
                Text(album.name).font(.geist(16)).foregroundStyle(.ink)
                Text(album.artist ?? "—").font(.geist(13)).foregroundStyle(.ink2)
            }
            Spacer(minLength: 0)
            if let plays = album.playCount {
                Text(playCount(plays)).font(.geistMono(13)).foregroundStyle(.ink3)
            }
        }
        .lineLimit(1)
        .frame(minHeight: 60)
        .contentShape(.rect)
    }
}
