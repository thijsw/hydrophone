import SwiftUI

/// Narrows the albums down to a genre or decade.
struct AlbumFilterMenu: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Menu {
            Button("All Albums") {
                Task { await library.changeAlbumFilter(to: .none) }
            }
            Picker("Genre", selection: selection) {
                ForEach(library.genres) { genre in
                    Text(genre.value).tag(LibraryModel.AlbumFilter.genre(genre.value))
                }
            }
            .pickerStyle(.menu)
            Picker("Decade", selection: selection) {
                ForEach(Array(stride(from: 2020, through: 1950, by: -10)), id: \.self) { decade in
                    Text(verbatim: "\(decade)s")
                        .tag(LibraryModel.AlbumFilter.years(from: decade, through: decade + 9))
                }
            }
            .pickerStyle(.menu)
        } label: {
            PillMenuLabel(label)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PillButtonStyle(kind: library.albumFilter == .none ? .outlined : .filled))
        .fixedSize()
        .help("Filter Albums")
    }

    private var selection: Binding<LibraryModel.AlbumFilter> {
        Binding(get: { library.albumFilter }, set: { filter in
            Task { await library.changeAlbumFilter(to: filter) }
        })
    }

    private var label: String {
        switch library.albumFilter {
        case .none: "Filter"
        case let .genre(name): name
        case let .years(from, _): "\(from)s"
        }
    }
}

struct AlbumSortMenu: View {
    /// Says how the albums are sorted now, unless given.
    var label: String?
    @Environment(LibraryModel.self) private var library

    private static let orders = [
        ("Recently Added", "newest"), ("Recently Played", "recent"), ("Most Played", "frequent"),
        ("Title", "alphabeticalByName"), ("Artist", "alphabeticalByArtist")
    ]

    var body: some View {
        Menu {
            Picker("Sort By", selection: Binding(
                get: { library.albumSortType },
                set: { type in Task { await library.changeAlbumSort(to: type) } }
            )) {
                ForEach(Self.orders, id: \.1) { Text($0.0).tag($0.1) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            PillMenuLabel(label ?? Self.orders.first { $0.1 == library.albumSortType }?.0 ?? "Sort")
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(PillButtonStyle())
        .fixedSize()
        // Genre/year are list *types* server-side, so an active filter owns
        // the ordering.
        .disabled(library.albumFilter != .none)
        .help("Sort Albums")
    }
}
