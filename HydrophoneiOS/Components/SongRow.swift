import SwiftUI

/// A song in a list: tap to play, touch and hold (or tap the dots) for the rest.
struct SongRow<Leading: View>: View {
    let song: Song
    /// Under the title, where it isn't obvious.
    var artist: String?
    /// The number or cover in front.
    @ViewBuilder var leading: Leading
    let play: () -> Void

    @Environment(PlayerModel.self) private var player
    @State private var isAddingPlaylist = false

    private var isCurrent: Bool { player.currentTrack?.id == song.id }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: play) {
                HStack(spacing: 12) {
                    Group {
                        if isCurrent {
                            Image(systemName: "chart.bar.fill").font(.system(size: 13)).foregroundStyle(.pulse)
                                .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                                .accessibilityLabel("Now playing")
                        } else {
                            leading
                        }
                    }
                    .frame(minWidth: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(song.title).font(.geist(16)).foregroundStyle(isCurrent ? .pulse : .ink)
                        if let artist { Text(artist).font(.geist(13)).foregroundStyle(.ink2) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(formatTime(song.duration)).font(.geistMono(13)).foregroundStyle(.ink3)
                }
                .frame(minHeight: 52)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Menu { menu } label: {
                Image(systemName: "ellipsis").font(.system(size: 15)).foregroundStyle(.ink2)
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(.rect)
            }
            .accessibilityLabel("More for \(song.title)")
        }
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12).inset(by: -8))
        .contextMenu { menu }
        .newPlaylistPrompt(isPresented: $isAddingPlaylist, songs: [song])
    }

    private var menu: some View { SongMenu(song: song, isAddingPlaylist: $isAddingPlaylist) }
}
