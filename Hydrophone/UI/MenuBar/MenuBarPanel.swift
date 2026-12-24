import SwiftUI

/// The player behind the menu-bar icon: what's on, what's next, and the way to
/// the windows.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(\.openWindow) private var openWindow
    private var toggleMiniPlayer = ToggleMiniPlayer()
    @State private var clock = QueueClock()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ArtworkView(coverArt: player.currentTrack?.coverArt, cacheKey: player.currentTrack?.artworkKey,
                            size: 56, cornerRadius: 6, placeholderSymbol: "waveform",
                            title: player.currentTrack.map { $0.album ?? $0.title })
                CurrentTrackText().frame(maxWidth: .infinity, alignment: .leading)
                if let song = player.currentTrack, let format = song.formatLabel {
                    Badge(text: format, isHiRes: song.isHiRes).fixedSize()
                }
            }
            ScrubberBar().padding(.top, 12)
            TransportCluster().padding(.top, 8).padding(.bottom, 12)
            if !player.upNext.isEmpty {
                line
                upNext
            }
            line.padding(.bottom, 6)
            PanelRow(title: "Open Hydrophone", note: "⌘0") {
                openWindow(id: "main")
                NSApp.activate()
            }
            PanelRow(title: app.isMiniPlayerOpen ? "Hide Mini Player" : "Show Mini Player", note: "⇧⌘M") {
                toggleMiniPlayer(in: app)
            }
            PanelRow(title: "Quit Hydrophone", note: "⌘Q") { NSApp.terminate(nil) }
        }
        .padding(12)
        .frame(width: 320)
        .task(id: QueueClock.id(of: player)) { await clock.follow(player) }
    }

    private var line: some View { Rectangle().fill(.hairline).frame(height: 1) }

    private var upNext: some View {
        let times = clock.times(for: player.upNext)
        let base = (player.currentIndex ?? -1) + 1
        return VStack(spacing: 0) {
            UpNextHeader(end: times.last).padding(.horizontal, 8).padding(.bottom, 4)
            ForEach(Array(player.upNext.prefix(3).enumerated()), id: \.offset) { offset, song in
                PanelRow(title: song.title, detail: song.artist,
                         note: times.indices.contains(offset) ? QueueClock.text(times[offset])
                            : formatTime(song.duration)) {
                    player.playFromQueue(at: base + offset)
                }
                .help("Play \(song.title)")
            }
        }
        .padding(.vertical, 8)
    }
}

/// A line that does something, like a menu item.
private struct PanelRow: View {
    let title: String
    var detail: String?
    let note: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                // One text, so that a long title leaves no sliver of the detail.
                Text(title).foregroundStyle(.ink) + Text(detail.map { "  \($0)" } ?? "").foregroundStyle(.ink2)
                Spacer(minLength: 0)
                Text(note).font(.geistMono(11)).foregroundStyle(.ink2).fixedSize()
            }
            .font(.geist(13))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color.primary.opacity(hovering ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
