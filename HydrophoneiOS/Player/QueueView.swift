import SwiftUI

/// The current song and what follows, with the time each will start. Hold a
/// song to move it, swipe to remove it.
struct QueueView: View {
    @Environment(PlayerModel.self) private var player
    @State private var clock = QueueClock()
    @State private var isSaving = false

    var body: some View {
        VStack(spacing: 0) {
            if let current = player.currentTrack { currentSong(current) }
            header
            list
        }
        .newPlaylistPrompt(isPresented: $isSaving, songs: player.queue)
        .task(id: QueueClock.id(of: player)) { await clock.follow(player) }
    }

    private func currentSong(_ song: Song) -> some View {
        HStack(spacing: 14) {
            ArtworkView(coverArt: song.coverArt, cacheKey: song.artworkKey, size: 60, cornerRadius: 8,
                        title: song.album ?? song.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.geist(17, .medium)).foregroundStyle(.pulse)
                Text(song.artist ?? "—").font(.geist(14)).foregroundStyle(.ink2)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            SongStar(song: song)
        }
        .padding(.top, 8).padding(.bottom, 14)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Eyebrow("Up next")
            if !player.upNext.isEmpty, let end = clock.times(for: player.upNext).last {
                Text("ends \(QueueClock.text(end))").font(.geistMono(13)).foregroundStyle(.ink2)
            }
            Spacer(minLength: 0)
            Group {
                Button("Save Queue as Playlist", systemImage: "text.badge.plus") { isSaving = true }
                Button("Clear Up Next", systemImage: "trash") { withAnimation { player.clearUpNext() } }
                    .disabled(player.upNext.isEmpty)
            }
            .buttonStyle(SymbolButtonStyle(size: 17, alignment: .trailing))
            .foregroundStyle(.ink2)
        }
        .lineLimit(1)
    }

    @ViewBuilder private var list: some View {
        if player.upNext.isEmpty {
            Text("Nothing up next").font(.geist(15)).foregroundStyle(.ink2)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let entries = Entry.list(of: player.upNext, startingAt: clock.times(for: player.upNext))
            List {
                ForEach(entries) { entry in
                    Button { player.playFromQueue(at: entry.index) } label: { row(entry) }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .swipeActions {
                            Button("Remove", systemImage: "minus.circle", role: .destructive) {
                                player.removeFromQueue(at: entry.index)
                            }
                        }
                }
                .onMove { offsets, destination in
                    guard let base = entries.first?.index else { return }
                    player.moveQueue(from: IndexSet(offsets.map { $0 + base }), to: destination + base)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
        }
    }

    private func row(_ entry: Entry) -> some View {
        HStack(spacing: 12) {
            ArtworkView(coverArt: entry.song.coverArt, cacheKey: entry.song.artworkKey, size: 42, cornerRadius: 5,
                        title: entry.song.album ?? entry.song.title)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.song.title).font(.geist(16)).foregroundStyle(.ink)
                Text(entry.song.artist ?? "—").font(.geist(13)).foregroundStyle(.ink2)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Text(entry.start.map(QueueClock.text) ?? formatTime(entry.song.duration))
                .font(.geistMono(13)).foregroundStyle(.ink2)
            Image(systemName: "line.3.horizontal").font(.system(size: 14)).foregroundStyle(.ink2)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 56)
        .contentShape(.rect)
    }

    /// An upcoming song. The same one can be in the queue twice, so it goes by
    /// its id and which of them it is; that also survives moving the others.
    private struct Entry: Identifiable {
        let id: String
        let song: Song
        /// In the whole queue.
        let index: Int
        let start: Date?

        static func list(of upNext: ArraySlice<Song>, startingAt starts: [Date]) -> [Entry] {
            var seen: [Song.ID: Int] = [:]
            return upNext.indices.map { index in
                let song = upNext[index], place = index - upNext.startIndex
                seen[song.id, default: 0] += 1
                return Entry(id: "\(song.id) \(seen[song.id] ?? 0)", song: song, index: index,
                             start: starts.indices.contains(place) ? starts[place] : nil)
            }
        }
    }
}
