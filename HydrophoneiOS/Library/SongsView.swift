import SwiftUI

/// Every song in the library, to filter and sort.
struct SongsView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerModel.self) private var player
    @AppStorage("songOrder") private var order = TrackColumn.title
    @State private var isFiltering = false
    /// What's listed. Kept, because sorting a whole library takes a moment.
    @State private var shown: [Song] = []

    private static let orders: [TrackColumn] = [.title, .artist, .album, .year, .plays]

    var body: some View {
        // A list rather than a stack: it can take tens of thousands of songs.
        List {
            controls.plainRow()
            ForEach(shown) { song in
                SongRow(song: song, subtitle: song.artistAndAlbum) {
                    player.play(tracks: shown, startAt: shown.firstIndex { $0.id == song.id } ?? 0)
                }
                .plainRow()
            }
            status.plainRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(.page)
        .navigationTitle("Songs")
        .sheet(isPresented: $isFiltering) { SongFilterView() }
        .task(id: library.catalog) { library.loadSongsIfNeeded() }
        .task(id: Listing(count: library.songs.count, catalog: library.catalog, order: order,
                          filter: library.songFilter)) {
            shown = await arrange(library.songs, by: library.songFilter, order: order)
        }
    }

    /// What the list depends on.
    private struct Listing: Equatable {
        let count: Int, catalog: Int, order: TrackColumn, filter: SongFilter
    }

    /// Off the main thread, which would stutter on a large library.
    private nonisolated func arrange(_ songs: [Song], by filter: SongFilter, order: TrackColumn) async -> [Song] {
        order.sorted(filter.apply(to: songs), ascending: order != .plays && order != .year)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Button { isFiltering = true } label: { PillMenuLabel("Filter") }
                .buttonStyle(PillButtonStyle(kind: library.songFilter.isActive ? .filled : .outlined))
            Menu {
                Picker("Sort By", selection: $order) {
                    ForEach(Self.orders, id: \.self) { Text($0.header).tag($0) }
                }
            } label: { PillMenuLabel(order.header) }
                .menuStyle(.button)
            Spacer(minLength: 0)
            Button("Shuffle", systemImage: "shuffle") { player.play(tracks: shown.shuffled()) }
                .disabled(shown.isEmpty)
        }
        .buttonStyle(PillButtonStyle())
        .lineLimit(1)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.vertical, 8)
    }

    /// Below the songs: how loading goes, or why there are none.
    @ViewBuilder private var status: some View {
        switch library.songsState {
        case .idle, .loading:
            HStack(spacing: 10) {
                LoadingIndicator()
                if library.songsReceived > 0 { note("\(songCount(library.songsReceived)) so far") }
            }
            .frame(maxWidth: .infinity).padding(.vertical, 24)
        case let .failed(message):
            LoadFailedView(title: "Can’t Load All Songs", message: message) { library.loadSongsIfNeeded() }
        case .loaded where library.songs.isEmpty:
            ContentUnavailableView("No Songs", systemImage: "music.note")
        case .loaded where shown.isEmpty && library.songFilter.isActive:
            ContentUnavailableView {
                Label("No Matching Songs", systemImage: "line.3.horizontal.decrease")
            } actions: {
                Button("Clear Filters") { library.songFilter = SongFilter() }.buttonStyle(PillButtonStyle())
            }
        case .loaded:
            note(library.songsAreSample ? "A random selection: this server can’t list every song"
                                        : songCount(shown.count))
                .frame(maxWidth: .infinity).padding(.vertical, 24)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.geistMono(13)).foregroundStyle(.ink3).multilineTextAlignment(.center)
    }
}

extension View {
    /// A list row like any other part of a page.
    func plainRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// Narrows the songs by genre, artist, album and lossless.
private struct SongFilterView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var library = library
        NavigationStack {
            Form {
                Section {
                    ForEach(SongFilter.Facet.allCases) { facet in
                        NavigationLink {
                            FacetPicker(facet: facet)
                        } label: {
                            LabeledContent(facet.rawValue.capitalized, value: summary(of: facet))
                        }
                    }
                    Toggle("Lossless Only", isOn: $library.songFilter.losslessOnly)
                }
                Section {
                    Button("Clear Filters") { library.songFilter = SongFilter() }
                        .disabled(!library.songFilter.isActive)
                }
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func summary(of facet: SongFilter.Facet) -> String {
        let chosen = library.songFilter[facet]
        guard let first = chosen.min() else { return "All" }
        return chosen.count > 1 ? "\(first) +\(chosen.count - 1)" : first
    }
}

private struct FacetPicker: View {
    let facet: SongFilter.Facet
    @Environment(LibraryModel.self) private var library
    @State private var search = ""
    @State private var options: [SongFilter.Option] = []

    private var matching: [SongFilter.Option] {
        search.isEmpty ? options : options.filter { $0.value.localizedStandardContains(search) }
    }

    var body: some View {
        List(matching) { option in
            let isChosen = library.songFilter[facet].contains(option.value)
            Button {
                if isChosen {
                    library.songFilter[facet].remove(option.value)
                } else {
                    library.songFilter[facet].insert(option.value)
                }
            } label: {
                HStack {
                    Text(option.value).foregroundStyle(Color.primary)
                    Spacer()
                    Text(option.count, format: .number).monospacedDigit().foregroundStyle(Color.secondary)
                    Image(systemName: "checkmark").fontWeight(.semibold).opacity(isChosen ? 1 : 0)
                }
            }
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle(facet.rawValue.capitalized)
        // This facet's options don't depend on its own choices.
        .task { options = library.songFilter.options(for: facet, in: library.songs) }
    }
}
