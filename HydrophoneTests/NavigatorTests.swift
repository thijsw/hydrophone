import Foundation
import Testing
@testable import Hydrophone

@MainActor
struct NavigatorTests {
    private let defaults: UserDefaults
    private let navigator: Navigator
    private let album = Album(id: "a1", name: "Kind of Blue")

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "NavigatorTests-\(UUID().uuidString)"))
        navigator = Navigator(defaults: defaults)
    }

    @Test func startsHomeAndReopensOnTheLastSection() {
        #expect(navigator.section == .home)
        navigator.open(.songs)
        #expect(Navigator(defaults: defaults).section == .songs)
    }

    @Test func goesBackAndForward() {
        navigator.open(.albums)
        navigator.openAlbum(album)
        navigator.goBack()
        #expect(navigator.place == .init(section: .albums))
        navigator.goBack()
        #expect(navigator.section == .home)
        #expect(!navigator.canGoBack)
        navigator.goForward()
        navigator.goForward()
        #expect(navigator.album == album)
        #expect(!navigator.canGoForward)
    }

    @Test func aNewPlaceDropsTheWayForward() {
        navigator.open(.albums)
        navigator.goBack()
        navigator.open(.songs)
        #expect(!navigator.canGoForward)
    }

    @Test func openingTheSamePlaceIsNotAStep() {
        navigator.open(.home)
        #expect(!navigator.canGoBack)
    }

    @Test func aDeletedPlaylistLeavesNoTrace() {
        navigator.open(.albums)
        navigator.open(.playlist(id: "p"))
        navigator.forget(.playlist(id: "p"))
        #expect(navigator.section == .albums)
        navigator.goBack()
        #expect(navigator.section == .home)
    }

    @Test func anotherServerForgetsAlbumsAndPlaylists() {
        navigator.open(.albums)
        navigator.openAlbum(album)
        navigator.reset()
        #expect(navigator.place == .init(section: .albums))
        #expect(!navigator.canGoBack)
    }

    @Test func openedArtistsAreStepsAndBrowsedOnesAreNot() {
        let (miles, burial, bjork) = (Artist(id: "m", name: "Miles"), Artist(id: "u", name: "Burial"),
                                      Artist(id: "b", name: "Björk"))
        navigator.openArtist(miles)
        navigator.showArtist(burial)
        navigator.openAlbum(album)
        navigator.openArtist(bjork)
        #expect(navigator.lastArtistID == "b")
        navigator.goBack()
        #expect(navigator.place == .init(section: .artists, artist: burial, album: album))
        navigator.goBack()
        #expect(navigator.place.artist == burial)
        navigator.goBack()
        #expect(navigator.section == .home)
    }
}
