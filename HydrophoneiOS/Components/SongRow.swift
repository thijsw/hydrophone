import SwiftUI

/// A song in a list: tap to play, touch and hold (or tap the dots) for the rest.
struct SongRow: View {
    enum Style {
        /// Its place on the album.
        case numbered
        /// Its cover, among songs of other albums.
        case cover
    }

    let song: Song
    var style = Style.cover
    /// Under the title.
    var subtitle: String?
    /// At the end, instead of how long it takes.
    var detail: String?
    let play: () -> Void

    @Environment(PlayerModel.self) private var player
    @Environment(\.editMode) private var editMode
    @State private var isAddingPlaylist = false

    private var isCurrent: Bool { player.currentTrack?.id == song.id }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: play) {
                HStack(spacing: 12) {
                    switch style {
                    case .numbered:
                        Group {
                            if isCurrent { bars } else {
                                Text(song.track.map(String.init) ?? "").font(.geistMono(14)).foregroundStyle(.ink3)
                            }
                        }
                        .frame(minWidth: 22)
                    case .cover:
                        ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey, size: 44, cornerRadius: 5,
                                    title: song.album ?? song.title)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(song.title).font(.geist(16)).foregroundStyle(isCurrent ? .pulse : .ink)
                        if let subtitle { Text(subtitle).font(.geist(13)).foregroundStyle(.ink2) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if isCurrent, style == .cover { bars }
                    Text(detail ?? formatTime(song.duration)).font(.geistMono(13)).foregroundStyle(.ink3)
                }
                .frame(minHeight: style == .cover ? 60 : 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            // Its room goes to the handles for moving and removing.
            if editMode?.wrappedValue.isEditing != true {
                Menu { menu } label: {
                    Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(.ink2)
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(.rect)
                }
                .accessibilityLabel("More for \(song.title)")
            }
        }
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12).inset(by: -8))
        .contextMenu { menu }
        .newPlaylistPrompt(isPresented: $isAddingPlaylist, songs: [song])
    }

    private var bars: some View {
        Image(systemName: "chart.bar.fill").font(.system(size: 13)).foregroundStyle(.pulse)
            .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
            .accessibilityLabel("Now playing")
    }

    private var menu: some View {
        SongMenu(song: song, isAddingPlaylist: $isAddingPlaylist, isOnAlbum: style == .numbered)
    }
}

extension Song {
    /// "Ada Lark — Meridian"
    var artistAndAlbum: String { [artist, album].compactMap(\.self).joined(separator: " — ") }
}

/// Songs on a page with other things; tapping one plays on through the rest.
struct SongList: View {
    let songs: [Song]
    var subtitle: (Song) -> String? = { $0.artistAndAlbum }
    var detail: (Song) -> String? = { _ in nil }
    @Environment(PlayerModel.self) private var player

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(songs.enumerated()), id: \.offset) { index, song in
                SongRow(song: song, subtitle: subtitle(song), detail: detail(song)) {
                    player.play(tracks: songs, startAt: index)
                }
            }
        }
    }
}
