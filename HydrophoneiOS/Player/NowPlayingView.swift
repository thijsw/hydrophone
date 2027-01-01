import SwiftUI

/// The player, over everything else: the cover or the queue, and the controls.
struct NowPlayingView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var isShowingQueue = false
    @State private var isAddingPlaylist = false
    @State private var tint: Color?

    var body: some View {
        if let song = player.currentTrack {
            VStack(spacing: 0) {
                header(song)
                if isShowingQueue {
                    QueueView()
                } else {
                    cover(song)
                    SongHeading(song: song).padding(.bottom, 14)
                }
                ScrubberBar(isStacked: true).padding(.bottom, 14)
                PlayerControls()
                footer.padding(.top, 14)
            }
            .padding(.horizontal, 28).padding(.top, 12).padding(.bottom, 8)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .showsNotices(at: .top, inset: 64)
            .presentationDragIndicator(.hidden)
            .presentationBackground { background }
            .newPlaylistPrompt(isPresented: $isAddingPlaylist, songs: [song])
            .task(id: song.artworkKey) {
                let image = await ArtworkCache.shared.image(coverArt: song.coverArt, cacheKey: song.artworkKey,
                                                                  size: 480)
                if Task.isCancelled { return }
                withAnimation { tint = image?.characteristicColor.map { Color(platform: $0) } }
            }
        }
    }

    private var background: some View {
        ZStack {
            Color.page
            tint?.opacity(colorScheme == .dark ? 0.5 : 0.18)
        }
        .ignoresSafeArea()
    }

    private func header(_ song: Song) -> some View {
        HStack {
            Button("Close Player", systemImage: "chevron.down") { dismiss() }
            Spacer(minLength: 0)
            Text(isShowingQueue ? "Queue" : "Playing from \(song.album ?? "—")")
                .font(.geist(15, .medium)).lineLimit(1)
            Spacer(minLength: 0)
            Menu("More", systemImage: "ellipsis") {
                SongMenu(song: song, isAddingPlaylist: $isAddingPlaylist, isPlayer: true)
            }
            .menuStyle(.button)
        }
        .fontWeight(.medium)
        .foregroundStyle(.ink)
        .buttonStyle(SymbolButtonStyle())
        .padding(.horizontal, -12)
    }

    private func cover(_ song: Song) -> some View {
        GeometryReader { geo in
            ArtworkView(song: song, size: max(min(geo.size.width, geo.size.height - 32), 0), cornerRadius: 14)
                .shadow(color: .black.opacity(0.35), radius: 25, y: 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var footer: some View {
        HStack {
            OutputButton()
            Spacer()
            Button(isShowingQueue ? "Hide Queue" : "Show Queue", systemImage: "list.bullet") {
                withAnimation(.easeInOut(duration: 0.22)) { isShowingQueue.toggle() }
            }
            .buttonStyle(PlayerToggleStyle(isOn: isShowingQueue))
        }
        .padding(.horizontal, -8)
    }
}

/// The song and artist, with the format and the star.
private struct SongHeading: View {
    let song: Song
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.geist(26, .medium)).kerning(-0.4).foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 10) {
                    Button(song.artist ?? "—") { router.showArtist(of: song) }
                        .buttonStyle(.plain)
                        .font(.geist(17)).foregroundStyle(.ink2)
                    if let format = song.formatLabel { Badge(text: format, isHiRes: song.isHiRes).fixedSize() }
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            SongStar(song: song)
        }
    }
}

struct SongStar: View {
    let song: Song
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let isStarred = library.isStarred(song)
        Button(isStarred ? "Unstar" : "Star", systemImage: isStarred ? "star.fill" : "star") {
            Task { await library.toggleStarred(song) }
        }
        .contentTransition(.symbolEffect(.replace))
        .buttonStyle(SymbolButtonStyle(size: 22, alignment: .trailing))
        .foregroundStyle(.ink)
    }
}

/// Shuffle, previous, play, next, repeat.
private struct PlayerControls: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 0) {
            Button("Shuffle", systemImage: "shuffle") { player.shuffle.toggle() }
                .buttonStyle(PlayerToggleStyle(isOn: player.shuffle))
            Spacer(minLength: 0)
            skip("Previous", "backward.fill", action: player.previous)
            Spacer(minLength: 0)
            Button(player.isPlaying ? "Pause" : "Play",
                   systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.togglePlayPause() }
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(SymbolButtonStyle(size: 28, room: CGSize(width: 72, height: 72)))
                .foregroundStyle(.inkInverse)
                .background(.ink, in: Circle())
                .overlay { BufferingRing(lineWidth: 3).padding(-6) }
            Spacer(minLength: 0)
            skip("Next", "forward.fill", action: player.next)
            Spacer(minLength: 0)
            Button("Repeat", systemImage: player.repeatMode == .one ? "repeat.1" : "repeat") { player.cycleRepeat() }
                .buttonStyle(PlayerToggleStyle(isOn: player.repeatMode != .off))
                .accessibilityValue(player.repeatMode == .one ? "One song" : player.repeatMode == .all ? "All" : "Off")
        }
        .padding(.horizontal, -8)
    }

    private func skip(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action)
            .buttonStyle(SymbolButtonStyle(size: 28, room: CGSize(width: 56, height: 56)))
            .foregroundStyle(.ink)
    }
}

/// A symbol that lights up while what it stands for is on.
private struct PlayerToggleStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 19))
            .foregroundStyle(isOn ? .ink : .ink2)
            .frame(width: 48, height: 44)
            .background(isOn ? .well : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
