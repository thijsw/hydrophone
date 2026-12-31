import QuickLook
import SwiftUI

/// Top of an album's or playlist's page: cover (full size on click), name,
/// `details` with the number of songs, and the buttons.
struct CollectionHeader<Details: View, Actions: View>: View {
    let coverArt: String?
    var cacheKey: String?
    let title: String
    let tracks: [Song]
    /// Keeps room for what the songs will add.
    var isLoading = false
    /// Texts to put on one line.
    @ViewBuilder var details: Details
    /// Next to Play and Shuffle.
    @ViewBuilder var actions: Actions
    /// Full-resolution cover staged for Quick Look.
    @State private var coverPreview: URL?

    var body: some View {
        HStack(alignment: .bottom, spacing: 24) {
            Button(action: previewCover) {
                ArtworkView(coverArt: coverArt, cacheKey: cacheKey, size: 176, cornerRadius: 8, title: title)
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
            }
            .buttonStyle(.plain)
            .help("Show full-size artwork")
            .accessibilityLabel("Show full-size artwork")

            VStack(alignment: .leading, spacing: 10) {
                PageTitle(title)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        details
                        if !tracks.isEmpty { Text("·") }
                        summary
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) { details }
                        summary
                    }
                }
                .font(.geist(14))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                if isLoading {
                    Badge(text: "FLAC").hidden()
                } else {
                    QualityBadges(tracks: tracks)
                }
                HStack(spacing: 8) {
                    PlayShuffleButtons(tracks: tracks)
                    actions
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 20)
        .quickLookPreview($coverPreview)
    }

    @ViewBuilder private var summary: some View {
        if !tracks.isEmpty { Text(trackSummary(tracks)).font(.geistMono(12)) }
    }

    private func previewCover() {
        Task {
            coverPreview = await ArtworkCache.shared.originalImageFileURL(
                coverArt: coverArt, cacheKey: cacheKey, displayName: title)
        }
    }
}
