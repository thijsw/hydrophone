import SwiftUI

/// The tabs, with the small player above them while there is something to play.
struct RootView: View {
    @Environment(PlayerModel.self) private var player
    @State private var router = Router()

    var body: some View {
        content
            // Above the tabs and the small player.
            .showsNotices(inset: 128)
            .sheet(isPresented: $router.isPlayerOpen) { NowPlayingView() }
            .environment(router)
            .alert("Can’t Play Song", isPresented: Binding(
                get: { player.lastError != nil },
                set: { if !$0 { player.clearError() } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(player.lastError ?? "")
            }
            // Songs were removed from the queue until none was left.
            .onChange(of: player.hasNowPlayingContent) { _, hasContent in
                if !hasContent { router.isPlayerOpen = false }
            }
    }

    @ViewBuilder private var content: some View {
        if #available(iOS 26.1, *) {
            tabs { $0 }.tabViewBottomAccessory(isEnabled: player.hasNowPlayingContent) { MiniPlayer() }
        } else {
            tabs { page in
                page.safeAreaInset(edge: .bottom, spacing: 0) {
                    if player.hasNowPlayingContent {
                        MiniPlayer()
                            .frame(height: 56)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                            .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
                            .padding(.horizontal, 8).padding(.bottom, 8)
                    }
                }
            }
        }
    }

    /// Search gets its own button next to the tabs where the system has that.
    @ViewBuilder private func tabs(_ page: @escaping (AnyView) -> some View) -> some View {
        if #available(iOS 18, *) {
            TabView(selection: $router.tab) {
                ForEach(RootTab.allCases, id: \.self) { tab in
                    Tab(tab.title, systemImage: tab.symbol, value: tab, role: tab == .search ? .search : nil) {
                        page(AnyView(root(of: tab)))
                    }
                }
            }
        } else {
            TabView(selection: $router.tab) {
                ForEach(RootTab.allCases, id: \.self) { tab in
                    page(AnyView(root(of: tab)))
                        .tabItem { Label(tab.title, systemImage: tab.symbol) }
                        .tag(tab)
                }
            }
        }
    }

    @ViewBuilder private func root(of tab: RootTab) -> some View {
        switch tab {
        case .home: TabPage(tab: tab) { HomeView() }
        case .library: TabPage(tab: tab) { LibraryView() }
        case .search: TabPage(tab: tab) { SearchView() }
        }
    }
}
