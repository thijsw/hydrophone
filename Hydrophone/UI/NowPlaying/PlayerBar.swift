import SwiftUI

/// The player under every page: what's on, the transport, and where it goes.
struct PlayerBar: View {
    @Binding var showQueue: Bool
    @State private var width: CGFloat = .infinity

    /// Next to the queue there isn't room for everything: the song's title goes first.
    private var isNarrow: Bool { width < 760 }
    private var isTiny: Bool { width < 560 }

    var body: some View {
        HStack(spacing: isNarrow ? 16 : 24) {
            CurrentTrackLabel(hasStar: !isNarrow)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 4) {
                TransportCluster()
                ScrubberBar()
            }
            .frame(minWidth: isNarrow ? 200 : 260, maxWidth: isNarrow ? 240 : 520)
            PlayerBarOutput(showQueue: $showQueue, hasDetails: !isNarrow, hasVolume: !isTiny)
                .frame(maxWidth: isNarrow ? nil : .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 72)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(.raised)
        .overlay(alignment: .top) { Rectangle().fill(.hairline).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Player")
    }
}

private struct CurrentTrackLabel: View {
    let hasStar: Bool
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(LibraryModel.self) private var library

    var body: some View {
        if let song = player.currentTrack {
            HStack(spacing: 12) {
                Button { app.showCurrentAlbum() } label: {
                    ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey,
                                size: 48, cornerRadius: 4, title: song.album ?? song.title)
                }
                .buttonStyle(.plain)
                .help("Show Album in Library")
                .accessibilityLabel("Show Album in Library")

                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.geist(13)).foregroundStyle(.ink)
                    Text([song.artist, song.album].compactMap(\.self).joined(separator: " — "))
                        .font(.geist(12)).foregroundStyle(.ink2)
                }
                .lineLimit(1)

                if hasStar {
                    StarButton(isStarred: library.isStarred(song)) {
                        Task { await library.toggleStarred(song) }
                    }
                }
            }
        } else {
            Text("Nothing playing").font(.geist(13)).foregroundStyle(.ink3)
        }
    }
}

private struct PlayerBarOutput: View {
    @Binding var showQueue: Bool
    /// With the format and the output device.
    let hasDetails: Bool
    let hasVolume: Bool
    @Environment(PlayerModel.self) private var player

    var body: some View {
        @Bindable var player = player
        HStack(spacing: 8) {
            if hasDetails, let song = player.currentTrack {
                if let format = song.formatLabel {
                    Badge(text: format, isHiRes: song.isHiRes).fixedSize()
                }
                if let device = player.outputDeviceName {
                    // All of the name or none of it: a stub says nothing.
                    ViewThatFits(in: .horizontal) {
                        Text(device)
                            .font(.geistMono(11)).foregroundStyle(.ink3)
                            .lineLimit(1)
                            .help("Playing on \(device)")
                        Color.clear.frame(width: 0, height: 1)
                    }
                }
            }
            Button { showQueue.toggle() } label: { Label("Queue", systemImage: "list.bullet") }
                .buttonStyle(IconButtonStyle(isOn: showQueue && player.hasNowPlayingContent))
                .disabled(!player.hasNowPlayingContent)
                .help(showQueue ? "Hide Queue" : "Show Queue")
            if hasVolume {
                Image(systemName: player.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12)).foregroundStyle(.ink2)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                SlimSlider(value: $player.volume)
                    .frame(width: 84)
                    .accessibilityLabel("Volume")
            }
        }
    }
}

/// Star toggle for a song or an album.
struct StarButton: View {
    let isStarred: Bool
    let action: () -> Void

    private var label: String { isStarred ? "Unstar" : "Star" }

    var body: some View {
        Button(action: action) { Label(label, systemImage: isStarred ? "star.fill" : "star") }
            .buttonStyle(IconButtonStyle())
            .help(label)
    }
}
