import SwiftUI

/// What the search field found: artists, albums and songs, the best matches
/// first.
struct SearchResultsView: View {
    let query: String
    @Environment(LibraryModel.self) private var library
    @State private var state: LibraryModel.Load<LibraryModel.SearchResults> = .loading
    /// Bumped to search again.
    @State private var attempt = 0

    var body: some View {
        Group {
            switch state {
            case .idle, .loading: ProgressView()
            case let .loaded(results) where results.isEmpty: ContentUnavailableView.search(text: query)
            case let .loaded(results): page(results)
            case let .failed(message):
                LoadFailedView(title: "Can’t Search", message: message) {
                    state = .loading
                    attempt += 1
                }
            }
        }
        .navigationTitle("Search")
        .task(id: "\(attempt) \(query)") { await search() }
    }

    private func page(_ results: LibraryModel.SearchResults) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if !results.artists.isEmpty {
                    Shelf(title: "Artists") {
                        ForEach(results.artists) { ArtistTile(artist: $0) }
                    }
                }
                if !results.albums.isEmpty { AlbumShelf(albums: results.albums) }
                if !results.songs.isEmpty {
                    SongsSection(tracks: results.songs, columns: [.title, .artist, .album, .quality, .time],
                                 autosaveKey: "search")
                }
            }
            .padding(.vertical, 24)
        }
    }

    /// Previous results stay visible meanwhile, so the page doesn't flash a
    /// spinner on every keystroke.
    private func search() async {
        // Not a request per keystroke.
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        let found: LibraryModel.Load<LibraryModel.SearchResults>
        do throws(SubsonicError) {
            found = .loaded(try await library.search(query))
        } catch {
            found = .failed(error.userMessage)
        }
        // Typing on cancels the request: that's no failure.
        if !Task.isCancelled { state = found }
    }
}
