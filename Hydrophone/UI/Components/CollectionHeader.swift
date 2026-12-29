import QuickLook
import SwiftUI

/// Top of an album's or playlist's page: cover (full size on click), name,
/// `details` with the number of songs, and the buttons.
struct CollectionHeader<Details: View, Actions: View>: View {
    let coverArt: String?
    var cacheKey: String?
    let title: String
    let tracks: [Song]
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
                HStack(spacing: 6) {
                    if let format = shared(\.qualityLabel) { Badge(text: format) }
                    if let resolution = shared(\.resolutionLabel) {
                        Badge(text: resolution, isHiRes: tracks.contains(where: \.isHiRes))
                    }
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

    /// A label all tracks have in common (nil for a mix).
    private func shared(_ label: (Song) -> String?) -> String? {
        let labels = Set(tracks.map(label))
        return labels.count == 1 ? labels.first ?? nil : nil
    }

    private func previewCover() {
        Task {
            coverPreview = await ArtworkCache.shared.originalImageFileURL(
                coverArt: coverArt, cacheKey: cacheKey, displayName: title)
        }
    }
}

/// Play + Shuffle for a collection (album, playlist). While one of its tracks
/// is on, Play turns into a lit Pause.
struct PlayShuffleButtons: View {
    let tracks: [Song]
    @Environment(PlayerModel.self) private var player

    private var isPlaying: Bool {
        guard player.isPlaying, let current = player.currentTrack?.id else { return false }
        return tracks.contains { $0.id == current }
    }

    var body: some View {
        Group {
            Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                if isPlaying { player.togglePlayPause() } else { player.play(tracks: tracks) }
            }
            .buttonStyle(PillButtonStyle(kind: isPlaying ? .playing : .filled))

            Button("Shuffle", systemImage: "shuffle") { player.play(tracks: tracks.shuffled()) }
                .buttonStyle(PillButtonStyle())
        }
        .disabled(tracks.isEmpty)
    }
}

/// "12 songs · 42:17", "1,204 songs · 3 days, 11 hr": what a list holds.
func trackSummary(_ tracks: [Song]) -> String {
    let songs = "\(tracks.count.formatted()) song\(tracks.count == 1 ? "" : "s")"
    let total = tracks.reduce(0) { $0 + ($1.duration ?? 0) }
    guard total > 0 else { return songs }
    guard total >= 3600 else { return "\(songs) · \(formatTime(total))" }
    let time = Duration.seconds(total)
        .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
    return "\(songs) · \(time)"
}
