import Foundation
import Observation

/// Where the main window is, and how it got there. The app draws places itself
/// instead of using a NavigationStack: an album opens over its section.
@MainActor
@Observable
final class Navigator {
    struct Place: Equatable {
        var section: SidebarSelection
        /// Artist shown in the Artists section (nil = the last one, or the first).
        var artist: Artist?
        /// Album opened over the section (nil = the section itself).
        var album: Album?
    }

    private(set) var place: Place {
        didSet {
            defaults.set(place.section.rawValue, forKey: Self.sectionKey)
            if let artist = place.artist { defaults.set(artist.id, forKey: Self.artistKey) }
        }
    }
    private var past: [Place] = []
    private var future: [Place] = []

    @ObservationIgnored private let defaults: UserDefaults
    private static let sectionKey = "sidebarSelection"
    private static let artistKey = "artistsSelectedID"

    /// Reopens on the last-used section.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.string(forKey: Self.sectionKey).flatMap(SidebarSelection.init(rawValue:))
        place = Place(section: saved ?? .home)
    }

    var section: SidebarSelection { place.section }
    var album: Album? { place.album }
    /// The place without an album over it.
    var root: Place { Place(section: place.section, artist: place.artist) }
    var lastArtistID: Artist.ID? { defaults.string(forKey: Self.artistKey) }
    var canGoBack: Bool { !past.isEmpty }
    var canGoForward: Bool { !future.isEmpty }

    /// Also how a section returns to its root when its row is clicked again.
    func open(_ section: SidebarSelection) { go(to: Place(section: section)) }
    func openAlbum(_ album: Album) { go(to: Place(section: section, artist: place.artist, album: album)) }
    func closeAlbum() { go(to: root) }
    func openArtist(_ artist: Artist) { go(to: Place(section: .artists, artist: artist)) }

    /// Browsing the artist list: not a step to go back to, or walking down it
    /// with the arrow keys would fill the history.
    func showArtist(_ artist: Artist) { place = Place(section: .artists, artist: artist) }

    func goBack() {
        guard let previous = past.popLast() else { return }
        future.append(place)
        place = previous
    }

    func goForward() {
        guard let next = future.popLast() else { return }
        past.append(place)
        place = next
    }

    /// The library was replaced: albums visited before don't exist any more.
    func reset() {
        past = []
        future = []
        if case .playlist = section { place = Place(section: .home) } else { place = Place(section: section) }
        defaults.removeObject(forKey: Self.artistKey)
    }

    /// A deleted playlist can't be visited again.
    func forget(_ section: SidebarSelection) {
        past.removeAll { $0.section == section }
        future.removeAll { $0.section == section }
        if self.section == section { place = Place(section: .albums) }
        while past.last == place { past.removeLast() }
        while future.last == place { future.removeLast() }
    }

    private func go(to next: Place) {
        guard next != place else { return }
        past.append(place)
        future = []
        place = next
    }
}
