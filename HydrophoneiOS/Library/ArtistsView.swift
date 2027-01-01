import SwiftUI

/// All artists with an album.
struct ArtistsView: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(library.artists) { artist in
                    NavigationLink(value: artist) { row(artist) }.buttonStyle(.plain)
                }
                if library.artists.isEmpty {
                    switch library.artistsState {
                    case .idle, .loading: LoadingIndicator().padding(.top, 120)
                    case .loaded: ContentUnavailableView("No Artists", systemImage: "music.mic")
                    case let .failed(message):
                        LoadFailedView(title: "Can’t Load Artists", message: message) {
                            Task { await library.loadArtistsIfNeeded() }
                        }
                    }
                }
            }
            .pageMargins().padding(.bottom, 24)
        }
        .background(.page)
        .navigationTitle("Artists")
        .task(id: library.catalog) { await library.loadArtistsIfNeeded() }
    }

    private func row(_ artist: Artist) -> some View {
        HStack(spacing: 14) {
            ArtworkView(coverArt: artist.coverArt, size: 48, cornerRadius: 24, title: artist.name)
            Text(artist.name).font(.geist(17)).foregroundStyle(.ink).lineLimit(1)
            Spacer(minLength: 0)
            if let count = artist.albumCount {
                Text(count, format: .number).font(.geistMono(13)).foregroundStyle(.ink3)
                    .accessibilityLabel(albumCount(count))
            }
        }
        .frame(minHeight: 64)
        .contentShape(.rect)
    }
}
