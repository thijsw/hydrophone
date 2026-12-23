import AppKit
import SwiftUI

/// The small window: the cover, what's on and the basic controls, floating
/// above other windows.
struct MiniPlayer: View {
    static let windowID = "mini"
    private static let width: CGFloat = 300
    private static let titleBarHeight = NSWindow.frameRect(forContentRect: .zero, styleMask: .titled).height

    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(\.openWindow) private var openWindow
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 0) {
            cover
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    CurrentTrackText().frame(maxWidth: .infinity, alignment: .leading)
                    TransportCluster(hasModes: false)
                }
                ScrubberBar()
            }
            .padding(.horizontal, 16)
            .frame(height: 108)
        }
        .frame(width: Self.width)
        .background(.page)
        // The cover goes up under the (invisible) title bar, which would
        // otherwise add its height to the window.
        .padding(.top, -Self.titleBarHeight)
        .background(WindowAccessor { $0.becomeMiniPlayer() })
        .onAppear { app.isMiniPlayerOpen = true }
        .onDisappear { app.isMiniPlayerOpen = false }
    }

    private var cover: some View {
        ArtworkView(coverArt: player.currentTrack?.coverArt, cacheKey: player.currentTrack?.artworkKey,
                    size: Self.width, cornerRadius: 0, placeholderSymbol: "waveform",
                    title: player.currentTrack.map { $0.album ?? $0.title })
            .overlay { WindowDragArea() }
            .overlay(alignment: .topTrailing) {
                Button {
                    openWindow(id: "main")
                    app.showCurrentAlbum()
                } label: { Label("Show Album in Library", systemImage: "macwindow") }
                    .buttonStyle(IconButtonStyle())
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                    .help("Show Album in Library")
                    .padding(8)
                    .opacity(hovering ? 1 : 0)
            }
            .onHover { hovering = $0 }
    }
}

/// Shows the mini player, or closes it.
@MainActor
struct ToggleMiniPlayer: DynamicProperty {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    func callAsFunction(in app: AppModel) {
        if app.isMiniPlayerOpen {
            dismissWindow(id: MiniPlayer.windowID)
        } else {
            openWindow(id: MiniPlayer.windowID)
        }
    }
}

/// Title and artist of the current track, for the small players.
struct CurrentTrackText: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(player.currentTrack?.title ?? "Nothing playing").font(.geist(14, .medium)).foregroundStyle(.ink)
            if let track = player.currentTrack {
                Text(track.artist ?? "—").font(.geist(13)).foregroundStyle(.ink2)
            }
        }
        .lineLimit(1)
    }
}

// MARK: - Window

private extension NSWindow {
    func becomeMiniPlayer() {
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }
}

/// Hands over the window a view ends up in.
private struct WindowAccessor: NSViewRepresentable {
    let configure: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = View()
        view.configure = configure
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class View: NSView {
        var configure: ((NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { configure?(window) }
        }
    }
}

/// Moves the window when dragged. (Letting the whole background do that would
/// move it along with the scrubber.)
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Area() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Area: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
