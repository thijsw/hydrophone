import SwiftUI

/// The way back into the music: the queue as it was left, or else the album
/// played last. Tinted by its cover.
struct HomeResumeCard: View {
    /// Show the album of the current song.
    let openCurrent: () -> Void
    let openAlbum: (Album) -> Void
    @Environment(MixModel.self) private var mixes
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player

    /// What Home says above it.
    static func greeting() -> String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "Good Morning"
        case 12..<18: "Good Afternoon"
        default: "Good Evening"
        }
    }

    /// A restored queue that hasn't been started yet. One that has played out
    /// leaves nothing to resume.
    private var waiting: Song? {
        player.state == .stopped && (player.position > 0 || !player.upNext.isEmpty) ? player.currentTrack : nil
    }
    /// What's playing already needs no way back.
    private var recent: Album? { library.homeRecent.first { $0.id != player.currentTrack?.albumId } }

    var body: some View {
        // Not the album first and then the queue.
        card.appears(when: !player.isRestoring)
    }

    @ViewBuilder private var card: some View {
        if let song = waiting {
            HomeCard(coverArt: song.coverArt, cacheKey: song.artworkKey, cover: song.album ?? song.title,
                     eyebrow: "Pick up where you left off", title: song.title,
                     detail: [song.artist, queueDetail].compactMap(\.self).joined(separator: " · "),
                     action: "Resume", play: player.togglePlayPause, open: openCurrent)
        } else if let album = recent {
            HomeCard(coverArt: album.coverArt, cacheKey: album.artworkKey, cover: album.name,
                     eyebrow: "Jump back in", title: album.name, detail: album.artist ?? "—",
                     action: "Play", play: { mixes.play(albums: [album]) }, open: { openAlbum(album) })
                .disabled(mixes.isPreparing)
        }
    }

    private var queueDetail: String {
        let time = "\(formatTime(player.position)) of \(formatTime(player.duration))"
        return player.upNext.isEmpty ? time : "\(time), \(player.upNext.count) more in queue"
    }
}

private struct HomeCard: View {
    let coverArt: String?
    let cacheKey: String?
    /// Name on the cover, for when it's missing.
    let cover: String
    let eyebrow: String
    let title: String
    let detail: String
    let action: String
    let play: () -> Void
    let open: () -> Void
    @State private var tint: Color?

    var body: some View {
        HStack(spacing: 20) {
            Button(action: open) {
                ArtworkView(coverArt: coverArt, cacheKey: cacheKey, size: 112, cornerRadius: 8, title: cover)
                    .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show Album")
            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(eyebrow)
                Text(title)
                    .font(.geist(24, .medium)).kerning(-0.4).foregroundStyle(.ink)
                    .lineLimit(2)
                Text(detail).font(.geist(13)).foregroundStyle(.ink2).lineLimit(2)
                Button(action, systemImage: "play.fill", action: play)
                    .buttonStyle(PillButtonStyle(kind: .filled))
                    .padding(.top, 8)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 12).fill(.hover)
            if let tint {
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: [tint.opacity(0.4), tint.opacity(0.08)],
                                         startPoint: .leading, endPoint: .trailing))
            }
        }
        .task(id: cacheKey) {
            let color = await ArtworkCache.shared.image(coverArt: coverArt, cacheKey: cacheKey, size: 320)?
                .characteristicColor
            if !Task.isCancelled { tint = color.map { Color(platform: $0) } }
        }
    }
}
