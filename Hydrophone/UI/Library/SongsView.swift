import SwiftUI

/// Every song in the library in one table, narrowed by genre, artist, album
/// and lossless.
struct SongsView: View {
    @Environment(LibraryModel.self) private var library
    @State private var selected: [Song] = []

    var body: some View {
        @Bindable var library = library
        let shown = library.songFilter.apply(to: library.songs)
        VStack(spacing: 0) {
            SongFilterBar(filter: $library.songFilter, songs: library.songs, shown: shown)
            content(shown)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            SongsStatusBar(shown: shown, selected: selected)
        }
        .navigationTitle("Songs")
    }

    @ViewBuilder private func content(_ shown: [Song]) -> some View {
        if !shown.isEmpty {
            TrackTableView(tracks: shown,
                           columns: [.title, .artist, .album, .year, .plays, .quality, .time],
                           sortAutosaveKey: "songs", initialSort: .artist,
                           // Restoring against the first page would land in
                           // the wrong place.
                           scrollAutosaveKey: isComplete ? "songs" : nil,
                           onSelectionChange: { selected = $0 })
        } else if !library.songs.isEmpty {
            ContentUnavailableView {
                Label("No Matching Songs", systemImage: "line.3.horizontal.decrease")
            } actions: {
                Button("Clear Filters") { library.songFilter = SongFilter() }
                    .buttonStyle(PillButtonStyle())
            }
        } else {
            switch library.songsState {
            case .idle, .loading: ProgressView()
            case .loaded: ContentUnavailableView("No Songs", systemImage: "music.note")
            case let .failed(message):
                ContentUnavailableView {
                    Label("Can’t Load Songs", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { library.loadSongsIfNeeded() }.buttonStyle(PillButtonStyle())
                }
            }
        }
    }

    private var isComplete: Bool {
        if case .loaded = library.songsState { return true }
        return false
    }
}

// MARK: - Filters

private struct SongFilterBar: View {
    @Binding var filter: SongFilter
    let songs: [Song]
    let shown: [Song]
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SongFilter.Facet.allCases) { facet in
                        FacetButton(facet: facet, filter: $filter, songs: songs)
                    }
                    Button("Lossless") { filter.losslessOnly.toggle() }
                        .buttonStyle(PillButtonStyle(kind: filter.losslessOnly ? .filled : .outlined))
                        .accessibilityAddTraits(filter.losslessOnly ? .isSelected : [])
                    if filter.isActive {
                        Button { filter = SongFilter() } label: { Label("Clear Filters", systemImage: "xmark") }
                            .buttonStyle(IconButtonStyle())
                            .help("Clear Filters")
                    }
                }
            }
            Button("Shuffle") { player.play(tracks: shown.shuffled()) }
                .buttonStyle(PillButtonStyle())
                .disabled(shown.isEmpty)
        }
        .padding(.horizontal, 20)
        .frame(height: 48)
    }
}

private struct FacetButton: View {
    let facet: SongFilter.Facet
    @Binding var filter: SongFilter
    let songs: [Song]
    @State private var isOpen = false

    private var name: String { facet.rawValue.capitalized }

    private var label: String {
        guard let first = filter[facet].min() else { return name }
        let others = filter[facet].count - 1
        return others > 0 ? "\(first) +\(others)" : first
    }

    var body: some View {
        Button { isOpen = true } label: {
            HStack(spacing: 6) {
                Text(label).lineLimit(1).frame(maxWidth: 160).fixedSize()
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .buttonStyle(PillButtonStyle(kind: filter[facet].isEmpty ? .outlined : .filled))
        .accessibilityLabel("\(name): \(filter[facet].isEmpty ? "all" : label)")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            FacetPicker(facet: facet, filter: $filter, songs: songs)
        }
    }
}

/// A searchable list: a menu would be endless with hundreds of artists.
private struct FacetPicker: View {
    let facet: SongFilter.Facet
    @Binding var filter: SongFilter
    let songs: [Song]
    @State private var search = ""
    @State private var options: [SongFilter.Option] = []

    private var matching: [SongFilter.Option] {
        search.isEmpty ? options : options.filter { $0.value.localizedStandardContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search \(facet.rawValue)s", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(10)
            Divider()
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(matching) { option in
                        Toggle(isOn: isChosen(option)) {
                            HStack {
                                Text(option.value).lineLimit(1)
                                Spacer()
                                Text(option.count, format: .number)
                                    .monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(CheckRowStyle())
                    }
                }
                .padding(6)
            }
        }
        .frame(width: 280, height: 360)
        // This facet's options don't depend on its own choices.
        .task { options = filter.options(for: facet, in: songs) }
        .onChange(of: songs.count) { options = filter.options(for: facet, in: songs) }
    }

    private func isChosen(_ option: SongFilter.Option) -> Binding<Bool> {
        Binding {
            filter[facet].contains(option.value)
        } set: { chosen in
            if chosen { filter[facet].insert(option.value) } else { filter[facet].remove(option.value) }
        }
    }
}

/// A row like a menu item: check mark, label, highlight under the pointer.
private struct CheckRowStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }

    private struct Row: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .opacity(configuration.isOn ? 1 : 0)
                    configuration.label
                }
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(.primary.opacity(hovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
        }
    }
}

// MARK: - Status

/// How much is shown or selected, and how loading is going.
private struct SongsStatusBar: View {
    let shown: [Song]
    let selected: [Song]
    @Environment(LibraryModel.self) private var library

    var body: some View {
        HStack {
            Text(selected.isEmpty ? summary(shown) : "\(summary(selected)) selected")
            Spacer()
            loading
        }
        .font(.geistMono(11)).foregroundStyle(.ink3)
        .lineLimit(1)
        .padding(.horizontal, 24)
        .frame(height: 28)
        .overlay(alignment: .top) { Rectangle().fill(.hairline).frame(height: 1) }
    }

    @ViewBuilder private var loading: some View {
        switch library.songsState {
        case .loading: Text("loading, \(library.songsReceived.formatted()) so far")
        case .failed where !library.songs.isEmpty:
            Text("list incomplete")
            Button("Try Again") { library.loadSongsIfNeeded() }.buttonStyle(.plain).foregroundStyle(.ink)
        case .loaded where library.songsAreSample: Text("a random selection: this server can’t list every song")
        default: EmptyView()
        }
    }

    private func summary(_ songs: [Song]) -> String {
        let seconds = songs.reduce(0) { $0 + ($1.duration ?? 0) }
        let time = Duration.seconds(seconds)
            .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
        return "\(songs.count.formatted()) song\(songs.count == 1 ? "" : "s") · \(time)"
    }
}
