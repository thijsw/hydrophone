import SwiftUI

/// The player under every page: what's on, the transport, and where it goes.
struct PlayerBar: View {
    @Binding var showQueue: Bool

    var body: some View {
        HStack(spacing: 24) {
            CurrentTrackLabel()
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 4) {
                TransportCluster()
                ScrubberBar()
            }
            .frame(minWidth: 260, maxWidth: 520)
            PlayerBarOutput(showQueue: $showQueue)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 72)
        .background(.raised)
        .overlay(alignment: .top) { Rectangle().fill(.hairline).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Player")
    }
}

private struct CurrentTrackLabel: View {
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
                    HStack(spacing: 6) {
                        Text(song.title).font(.geist(13)).foregroundStyle(.ink)
                        if let format = song.formatLabel {
                            Badge(text: format, isHiRes: song.isHiRes, isSmall: true).fixedSize()
                        }
                    }
                    Text([song.artist, song.album].compactMap(\.self).joined(separator: " — "))
                        .font(.geist(12)).foregroundStyle(.ink2)
                }
                .lineLimit(1)

                StarButton(isStarred: library.isStarred(song)) {
                    Task { await library.toggleStarred(song) }
                }
            }
        } else {
            Text("Nothing playing").font(.geist(13)).foregroundStyle(.ink3)
        }
    }
}

private struct PlayerBarOutput: View {
    @Binding var showQueue: Bool
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 16) {
            // In line with the rows of the transport: buttons above, slider below.
            VStack(alignment: .leading, spacing: 4) {
                OutputMenu().frame(height: 32)
                VolumeControl()
            }
            .frame(maxWidth: 184, alignment: .leading)
            Button { showQueue.toggle() } label: { Label("Queue", systemImage: "list.bullet") }
                .buttonStyle(IconButtonStyle(isOn: showQueue && player.hasNowPlayingContent))
                .disabled(!player.hasNowPlayingContent)
                .help(showQueue ? "Hide Queue" : "Show Queue")
        }
    }
}

/// The output device, and a menu to choose another.
private struct OutputMenu: View {
    @Environment(OutputModel.self) private var output

    private var name: String { output.current?.name ?? "No Output" }

    var body: some View {
        Menu {
            OutputDevicePicker(title: "Play Hydrophone On").pickerStyle(.inline)
            Divider()
            SettingsLink { Text("Settings…") }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: output.current?.symbol ?? "hifispeaker")
                    .font(.system(size: 12)).frame(width: 18)
                Text(name).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(QuietButtonStyle())
        // The symbol lines up with the volume's, the highlight goes around it.
        .padding(.leading, -QuietButtonStyle.inset)
        .help("Playing on \(name)")
        .accessibilityLabel("Output device")
        .accessibilityValue(name)
    }
}

private struct VolumeControl: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        @Bindable var player = player
        let isMuted = player.volume == 0
        HStack(spacing: 6) {
            Button { player.toggleMute() } label: {
                Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 12)).foregroundStyle(.ink2)
                    .frame(width: 18, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isMuted ? "Unmute" : "Mute")
            .accessibilityLabel(isMuted ? "Unmute" : "Mute")
            // Quieter than the scrubber, which says something about the song.
            SlimSlider(value: $player.volume, fill: .ink2, activeFill: .ink)
                .accessibilityLabel("Volume")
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
