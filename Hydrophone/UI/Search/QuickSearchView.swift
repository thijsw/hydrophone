import SwiftUI

/// Quick search (⌘K): find anything and play, queue or open it, or give a
/// command, without leaving the keyboard. Floats over the window.
struct QuickSearchView: View {
    let onClose: () -> Void
    @State private var search: QuickSearch
    /// Where the pointer was when it last selected something: rows scrolling
    /// past underneath a resting pointer don't count.
    @State private var pointer = NSEvent.mouseLocation
    private let app: AppModel

    init(app: AppModel, onClose: @escaping () -> Void) {
        self.app = app
        self.onClose = onClose
        _search = State(initialValue: QuickSearch(app: app) { item, action in
            if app.perform(action, on: item) { onClose() }
        })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(.ink2)
                QuickSearchField(text: $search.query, onMove: search.moveSelection,
                                 onAction: search.perform, onClose: onClose)
                hint("esc")
            }
            .padding(.horizontal, 20)
            .frame(height: 56)
            line
            results.frame(maxHeight: 430)
            line
            HStack(spacing: 20) {
                hint("↩ play")
                hint("⌥↩ play next")
                hint("⌘↩ queue")
                hint("→ open")
                Spacer()
                if search.isSearching { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 20)
            .frame(height: 36)
        }
        .frame(maxWidth: 640)
        .modifier(FloatingPanel(cornerRadius: 20))
        .task(id: search.query) { await search.search() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Quick Search")
        .accessibilityAddTraits(.isModal)
    }

    private var line: some View { Rectangle().fill(.hairline).frame(height: 1) }

    private func hint(_ text: String) -> some View {
        Text(text).font(.geistMono(11)).foregroundStyle(.ink2).fixedSize()
    }

    private var results: some View {
        let selectedID = search.selected?.id
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let failure = search.failure {
                        Text("Can’t search: \(failure)").font(.geist(13)).foregroundStyle(.ink2).padding(12)
                    }
                    ForEach(search.groups) { group in
                        Eyebrow(group.title).padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 6)
                        ForEach(group.items) { item in
                            row(item, isSelected: item.id == selectedID)
                        }
                    }
                    if search.groups.isEmpty, search.failure == nil, !search.isSearching {
                        VStack(spacing: 4) {
                            Text("Nothing matches “\(search.query)”").font(.geist(13, .medium)).foregroundStyle(.ink)
                            Text("Try part of a title, an artist or a command.")
                                .font(.geist(13)).foregroundStyle(.ink2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                    }
                }
                .padding(8)
            }
            .onChange(of: selectedID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }

    private func row(_ item: QuickSearch.Item, isSelected: Bool) -> some View {
        Button {
            search.select(item)
            search.perform(.play)
        } label: {
            HStack(spacing: 12) {
                cover(of: item).frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text(search.name(of: item)).font(.geist(13, .medium)).foregroundStyle(.ink)
                    if let detail = detail(of: item) {
                        Text(detail).font(.geist(12)).foregroundStyle(.ink2)
                    }
                }
                Spacer(minLength: 0)
                if let note = note(on: item) { hint(note) }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 44)
            // `Color.primary`: the plain `.primary` style all but vanishes on glass.
            .background(Color.primary.opacity(isSelected ? 0.1 : 0),
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(item.id)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onContinuousHover { phase in
            guard case .active = phase, NSEvent.mouseLocation != pointer else { return }
            pointer = NSEvent.mouseLocation
            search.select(item)
        }
    }

    // MARK: - Parts of a row

    @ViewBuilder
    private func cover(of item: QuickSearch.Item) -> some View {
        switch item {
        case let .album(album):
            ArtworkView(coverArt: album.coverArt, cacheKey: album.artworkKey, size: 32, cornerRadius: 4,
                        title: album.name)
        case let .song(song):
            ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey, size: 32, cornerRadius: 4,
                        title: song.album ?? song.title)
        case let .artist(artist):
            ArtworkView(coverArt: artist.coverArt, size: 32, cornerRadius: 16, title: artist.name)
        case let .playlist(playlist):
            ArtworkView(coverArt: playlist.coverArt, size: 32, cornerRadius: 4, title: playlist.name)
        case .command:
            Text("›").font(.geistMono(15)).foregroundStyle(.ink2)
        }
    }

    private func detail(of item: QuickSearch.Item) -> String? {
        let parts: [String?] = switch item {
        case let .album(album): [album.artist, album.year.map(String.init)]
        case let .song(song): [song.artist, song.album]
        case .artist, .playlist: []
        case let .command(command): [command.detail(in: app)]
        }
        let known = parts.compactMap(\.self)
        return known.isEmpty ? nil : known.joined(separator: " · ")
    }

    private func note(on item: QuickSearch.Item) -> String? {
        func count(_ number: Int?, _ noun: String) -> String? {
            number.map { "\($0) \(noun)\($0 == 1 ? "" : "s")" }
        }
        return switch item {
        case let .album(album): count(album.songCount, "song")
        case let .song(song): formatTime(song.duration)
        case let .artist(artist): count(artist.albumCount, "album")
        case let .playlist(playlist): count(playlist.songCount, "song")
        case let .command(command): command.shortcut?.label
        }
    }
}

/// A sheet of glass above the page; frosted before macOS 26.
private struct FloatingPanel: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        if #available(macOS 26, *) {
            content.clipShape(shape).glassEffect(.regular, in: shape)
        } else {
            content
                .background(.regularMaterial)
                .clipShape(shape)
                .overlay { shape.strokeBorder(.primary.opacity(0.14)) }
                .shadow(color: .black.opacity(0.35), radius: 16, y: 12)
        }
    }
}
