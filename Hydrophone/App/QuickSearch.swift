import Foundation
import Observation

/// Quick search (⌘K): music, playlists and commands for one query, and which
/// of them is selected.
@MainActor
@Observable
final class QuickSearch {
    enum Item: Identifiable {
        case album(Album), song(Song), artist(Artist), playlist(Playlist), command(AppCommand)

        var id: String {
            switch self {
            case let .album(album): "album-\(album.id)"
            case let .song(song): "song-\(song.id)"
            case let .artist(artist): "artist-\(artist.id)"
            case let .playlist(playlist): "playlist-\(playlist.id)"
            case let .command(command): "command-\(command)"
            }
        }
    }

    struct Group: Identifiable {
        let title: String
        let items: [Item]
        var id: String { title }
    }

    /// What to do with the selected item.
    enum Action { case play, playNext, enqueue, open }

    var query = "" {
        didSet {
            guard query != oldValue else { return }
            chosenID = nil
            waiting = nil
            isSearching = !trimmed.isEmpty
        }
    }
    private(set) var found = LibraryModel.SearchResults()
    private(set) var failure: String?
    /// What's found so far belongs to an earlier query.
    private(set) var isSearching = false
    /// Selected with the arrows or the mouse; until then it's the best match.
    private var chosenID: Item.ID?
    /// Asked for before the results were in.
    private var waiting: Action?

    private let app: AppModel
    private let onPerform: (Item, Action) -> Void

    init(app: AppModel, onPerform: @escaping (Item, Action) -> Void) {
        self.app = app
        self.onPerform = onPerform
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: - What to show

    var groups: [Group] {
        let commands = AppCommand.all.filter { $0.isEnabled(in: app) && Self.matches($0.title(in: app), query) }
        var groups = [Group(title: "Commands", items: commands.map(Item.command))]
        if !trimmed.isEmpty {
            let playlists = app.library.playlists.filter { Self.matches($0.name, query) }
            groups = [Group(title: "Albums", items: found.albums.prefix(4).map(Item.album)),
                      Group(title: "Songs", items: found.songs.prefix(5).map(Item.song)),
                      Group(title: "Artists", items: found.artists.prefix(3).map(Item.artist)),
                      Group(title: "Playlists", items: playlists.prefix(3).map(Item.playlist))] + groups
        }
        return groups.filter { !$0.items.isEmpty }
    }

    private var items: [Item] { groups.flatMap(\.items) }

    var selected: Item? {
        let items = items
        return items.first { $0.id == chosenID }
            ?? items.first { Self.startsWith(name(of: $0), trimmed) }
            // The server matches loosely: "go art" finds songs, too.
            ?? items.first { Self.matches(name(of: $0), query) }
            ?? items.first
    }

    func name(of item: Item) -> String {
        switch item {
        case let .album(album): album.name
        case let .song(song): song.title
        case let .artist(artist): artist.name
        case let .playlist(playlist): playlist.name
        case let .command(command): command.title(in: app)
        }
    }

    /// Every word typed begins a word of the name: "sh lib" finds "Shuffle
    /// Library".
    nonisolated static func matches(_ name: String, _ query: String) -> Bool {
        let words = name.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return query.split(whereSeparator: \.isWhitespace)
            .allSatisfy { typed in words.contains { startsWith($0, String(typed)) } }
    }

    private nonisolated static func startsWith(_ text: String, _ start: String) -> Bool {
        text.range(of: start, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
    }

    // MARK: - Finding and choosing

    /// Look up the current query; cancelled when it changes.
    func search() async {
        failure = nil
        guard !trimmed.isEmpty else {
            found = LibraryModel.SearchResults()
            return
        }
        // Not a request per keystroke.
        try? await Task.sleep(for: .milliseconds(150))
        if Task.isCancelled { return }
        let result: Result<LibraryModel.SearchResults, SubsonicError>
        do throws(SubsonicError) {
            result = .success(try await app.library.search(query))
        } catch {
            result = .failure(error)
        }
        if Task.isCancelled { return }
        switch result {
        case let .success(results): found = results
        case let .failure(error): (found, failure) = (LibraryModel.SearchResults(), error.userMessage)
        }
        isSearching = false
        if let waiting { perform(waiting) }
    }

    func select(_ item: Item) { chosenID = item.id }

    /// Down (1) or up (-1) the list, around the ends.
    func moveSelection(by step: Int) {
        let items = items
        guard let index = items.firstIndex(where: { $0.id == selected?.id }) else { return }
        chosenID = items[(index + step + items.count) % items.count].id
    }

    /// Act on the selected item. Before the results for what was typed are in,
    /// that would be an old one: then it happens once they are.
    func perform(_ action: Action) {
        if isSearching, chosenID == nil {
            waiting = action
        } else if let selected {
            waiting = nil
            onPerform(selected, action)
        }
    }
}
