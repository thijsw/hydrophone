import SwiftUI
import UniformTypeIdentifiers

/// The queue beside the page: the current track, then what follows, with
/// drag-to-reorder, play-from-here and the time each track will start.
struct QueuePanel: View {
    @Environment(PlayerModel.self) private var player
    @State private var clock = QueueClock()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let current = player.currentTrack {
                CurrentTrackCard(song: current).padding(.horizontal, 8)
            }
            UpNextHeader(end: player.upNext.isEmpty ? nil : clock.times(for: player.upNext).last)
                .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 6)
            queue
        }
        .task(id: QueueClock.id(of: player)) { await clock.follow(player) }
    }

    @ViewBuilder private var queue: some View {
        if player.upNext.isEmpty {
            Text("Nothing up next")
                .font(.geist(13)).foregroundStyle(.ink3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .dropDestination(for: DraggedTrack.self) { items, _ in
                    // Multi-item drops arrive in no guaranteed order — the
                    // source row index restores the on-screen order.
                    let songs = items.sorted { $0.index < $1.index }.compactMap(\.song)
                    guard !songs.isEmpty else { return false }
                    player.enqueue(songs)
                    return true
                }
        } else {
            // The ForEach holds only the upcoming slice (no conditional
            // rows — those break the List's row-drag reordering); its
            // local indices map back to queue offsets via `base`.
            let base = (player.currentIndex ?? -1) + 1
            let starts = clock.times(for: player.upNext)
            List {
                // NOTE: no tap gestures / contentShape on these rows —
                // they claim the mouse-down and kill .onMove row dragging.
                // Play-from-here is the hover button and the context menu.
                // Positional identity: the same song can sit in the queue
                // twice, and duplicate ids make SwiftUI coalesce rows
                // (shared hover state, callbacks bound to the first
                // instance, phantom removals).
                ForEach(Array(player.upNext.enumerated()), id: \.offset) { pair in
                    QueueRow(song: pair.element,
                             start: starts.indices.contains(pair.offset) ? starts[pair.offset] : nil,
                             onPlay: { player.playFromQueue(at: base + pair.offset) },
                             onRemove: { player.removeFromQueue(at: base + pair.offset) })
                        .contextMenu {
                            Button("Play") { player.playFromQueue(at: base + pair.offset) }
                            Button("Remove", role: .destructive) {
                                player.removeFromQueue(at: base + pair.offset)
                            }
                        }
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                }
                .onMove { offsets, destination in
                    player.moveQueue(from: IndexSet(offsets.map { $0 + base }),
                                     to: destination + base)
                }
                // External drops (rows dragged from any track table)
                // insert at the drop position; internal reorders still go
                // through .onMove.
                .onInsert(of: [.json]) { position, providers in
                    insertDropped(providers, at: base + position)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    /// Decode `DraggedTrack` payloads from dropped item providers and insert
    /// their songs at the given queue index. Provider order isn't guaranteed
    /// for multi-item drags — the payloads' source row indices restore the
    /// order the user grabbed.
    private func insertDropped(_ providers: [NSItemProvider], at index: Int) {
        Task {
            var dropped: [DraggedTrack] = []
            for provider in providers {
                let data: Data? = await withCheckedContinuation { continuation in
                    _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.json.identifier) { data, _ in
                        continuation.resume(returning: data)
                    }
                }
                if let data,
                   let dragged = try? JSONDecoder().decode(DraggedTrack.self, from: data) {
                    dropped.append(dragged)
                }
            }
            let songs = dropped.sorted { $0.index < $1.index }.compactMap(\.song)
            player.insertInQueue(songs, at: index)
        }
    }
}

/// Above the queue, in the window's title bar.
struct QueueHeader: View {
    @Environment(PlayerModel.self) private var player
    @Environment(LibraryModel.self) private var library
    @State private var showSave = false
    @State private var playlistName = ""

    var body: some View {
        // Mirrors the toolbar's back and forward buttons at the other end.
        HStack(spacing: 8) {
            Text("Queue").font(.geist(13, .medium)).foregroundStyle(.ink)
            Spacer()
            Button {
                playlistName = ""
                showSave = true
            } label: { Label("Save Queue as Playlist", systemImage: "text.badge.plus") }
                .help("Save Queue as Playlist")
            Button { player.clearUpNext() } label: { Label("Clear Up Next", systemImage: "trash") }
                .help("Clear Up Next")
                .disabled(player.upNext.isEmpty)
        }
        .buttonStyle(IconButtonStyle())
        .padding(.leading, 16).padding(.trailing, 14).padding(.bottom, 1)
        .frame(maxHeight: .infinity)
        .alert("Save Queue as Playlist", isPresented: $showSave) {
            TextField("Name", text: $playlistName)
            Button("Save") {
                let name = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
                let ids = player.queue.map(\.id)
                guard !name.isEmpty else { return }
                Task { await library.createPlaylist(name: name, songIds: ids) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// Above the upcoming tracks, with the time the last one ends.
struct UpNextHeader: View {
    var end: Date?

    var body: some View {
        HStack {
            Eyebrow("Up next")
            Spacer()
            if let end {
                Text("ends \(QueueClock.text(end))").font(.geistMono(11)).foregroundStyle(.ink3)
            }
        }
    }
}

private struct CurrentTrackCard: View {
    let song: Song

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey,
                        size: 40, cornerRadius: 4, title: song.album ?? song.title)
            VStack(alignment: .leading, spacing: 1) {
                Text(song.title).font(.geist(13)).foregroundStyle(.pulse)
                Text(song.artist ?? "—").font(.geist(12)).foregroundStyle(.ink2)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text(formatTime(song.duration)).font(.geistMono(11)).foregroundStyle(.ink3)
        }
        .padding(10)
        .background(.hover, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Now playing: \(song.title), \(song.artist ?? "unknown artist")")
    }
}

/// Hovering reveals a play button over the artwork and swaps the time for a
/// remove button — buttons only, so the row body stays free for dragging.
private struct QueueRow: View {
    let song: Song
    var start: Date?
    var onPlay: () -> Void
    var onRemove: () -> Void
    @State private var hovering = false
    private static let height: CGFloat = 48
    private static let inset: CGFloat = 8

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlay) {
                ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey,
                            size: 36, cornerRadius: 4, title: song.album ?? song.title)
                    .overlay {
                        if hovering {
                            RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.5))
                            Image(systemName: "play.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.white)
                        }
                    }
            }
            .buttonStyle(.plain)
            .help("Play")
            .accessibilityLabel("Play \(song.title)")

            VStack(alignment: .leading, spacing: 1) {
                Text(song.title).font(.geist(13)).foregroundStyle(.ink)
                Text(song.artist ?? "—").font(.geist(12)).foregroundStyle(.ink2)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if hovering {
                // The whole end of the row, so that clicking again in about the
                // same place removes the next song.
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .padding(.trailing, Self.inset)
                        .frame(width: 40, height: Self.height, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -Self.inset)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.ink2)
                .help("Remove")
                .accessibilityLabel("Remove \(song.title)")
            } else {
                Text(start.map(QueueClock.text) ?? formatTime(song.duration))
                    .font(.geistMono(11)).foregroundStyle(.ink3)
            }
        }
        .padding(.horizontal, Self.inset)
        .frame(height: Self.height)
        .background(hovering ? .hover : .clear, in: RoundedRectangle(cornerRadius: 6))
        .onHover { hovering = $0 }
    }
}
