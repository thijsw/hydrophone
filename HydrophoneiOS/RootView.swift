import SwiftUI

/// The tabs, with the small player above them while there is something to play.
struct RootView: View {
    @Environment(PlayerModel.self) private var player
    @State private var tab = RootTab.library

    var body: some View {
        content.alert("Can't Play Song", isPresented: Binding(
            get: { player.lastError != nil },
            set: { if !$0 { player.clearError() } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.lastError ?? "")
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
            TabView(selection: $tab) {
                ForEach(RootTab.allCases, id: \.self) { tab in
                    Tab(tab.title, systemImage: tab.symbol, value: tab, role: tab == .search ? .search : nil) {
                        page(AnyView(tab.page))
                    }
                }
            }
        } else {
            TabView(selection: $tab) {
                ForEach(RootTab.allCases, id: \.self) { tab in
                    page(AnyView(tab.page))
                        .tabItem { Label(tab.title, systemImage: tab.symbol) }
                        .tag(tab)
                }
            }
        }
    }
}

private enum RootTab: CaseIterable {
    case home, library, search

    var title: String {
        switch self {
        case .home: "Home"
        case .library: "Library"
        case .search: "Search"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .library: "books.vertical"
        case .search: "magnifyingglass"
        }
    }

    @MainActor @ViewBuilder var page: some View {
        switch self {
        case .home: UnbuiltView(title: "Home")
        case .library: LibraryView()
        case .search: UnbuiltView(title: "Search")
        }
    }
}

/// Holds the place of a page that is still to come.
struct UnbuiltView: View {
    let title: String

    var body: some View {
        ContentUnavailableView(title, systemImage: "hammer", description: Text("Not built yet."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.page)
    }
}
