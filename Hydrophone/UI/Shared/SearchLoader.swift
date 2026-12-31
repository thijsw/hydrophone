import SwiftUI

/// Searches the library while the query is being typed, and shows what it
/// found with `content`.
struct SearchLoader<Content: View>: View {
    let query: String
    @ViewBuilder let content: (LibraryModel.SearchResults) -> Content
    @Environment(LibraryModel.self) private var library
    @State private var state: LibraryModel.Load<LibraryModel.SearchResults> = .loading
    /// Bumped to search again.
    @State private var attempt = 0

    var body: some View {
        Group {
            switch state {
            case .idle, .loading: LoadingIndicator()
            case let .loaded(results) where results.isEmpty: ContentUnavailableView.search(text: query)
            case let .loaded(results): content(results)
            case let .failed(message):
                LoadFailedView(title: "Can’t Search", message: message) {
                    state = .loading
                    attempt += 1
                }
            }
        }
        .task(id: "\(attempt) \(query)") { await search() }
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
