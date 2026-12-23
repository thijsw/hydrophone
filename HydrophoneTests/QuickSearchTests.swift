import SwiftUI
import Testing
@testable import Hydrophone

/// The test host has no server, so searches fail fast and only commands match.
@MainActor
struct QuickSearchTests {
    private final class Log { var entries: [String] = [] }
    private let log = Log()
    private let search: QuickSearch

    init() {
        let log = log
        search = QuickSearch(app: AppModel()) { item, action in log.entries.append("\(action) \(item.id)") }
    }

    @Test func everyTypedWordBeginsAWordOfTheName() {
        #expect(QuickSearch.matches("Shuffle Library", "sh lib"))
        #expect(QuickSearch.matches("Björk", "bjor"))
        #expect(QuickSearch.matches("Kind of Blue", "BLUE kind"))
        #expect(!QuickSearch.matches("Shuffle Library", "uffle"))
        #expect(!QuickSearch.matches("Shuffle Library", "shuffle songs"))
    }

    @Test func withoutAQueryItListsWhatCanBeDone() {
        #expect(search.groups.map(\.title) == ["Commands"])
        // Nothing plays and there's no server: only going places is left.
        #expect(search.selected?.id == "command-\(AppCommand.open(.home))")
    }

    @Test func theSelectionGoesAroundTheEnds() {
        let first = search.selected?.id
        search.moveSelection(by: -1)
        #expect(search.selected?.id == "command-\(AppCommand.open(.starred))")
        search.moveSelection(by: 1)
        #expect(search.selected?.id == first)
    }

    @Test func returnWaitsForTheResults() async {
        search.query = "go song"
        search.perform(.play)
        #expect(log.entries.isEmpty)
        await search.search()
        #expect(log.entries == ["play command-\(AppCommand.open(.songs))"])
        #expect(search.failure != nil)
    }

    @Test func typingOnForgetsTheReturn() async {
        search.query = "go song"
        search.perform(.play)
        search.query = "go songs please"
        await search.search()
        #expect(log.entries.isEmpty)
    }

    @Test func shortcutsReadLikeMenus() {
        #expect(AppCommand.showAlbum.shortcut?.label == "⇧⌘L")
        #expect(AppCommand.next.shortcut?.label == "⌘→")
        #expect(AppCommand.playPause.shortcut?.label == "Space")
    }
}
