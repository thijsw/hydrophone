import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// NSTableView subclass that surfaces a per-row context menu and Return-to-play.
private final class InnerTableView: NSTableView {
    var contextMenuProvider: ((IndexSet) -> NSMenu?)?
    var onReturn: (() -> Void)?
    /// Disc headers are not selectable; programmatic selection must skip them
    /// (`selectRowIndexes` bypasses the shouldSelect delegate).
    var selectableRow: ((Int) -> Bool)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let row = self.row(at: point)
        guard row >= 0, selectableRow?(row) != false else { return nil }
        if !selectedRowIndexes.contains(row) {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        return contextMenuProvider?(selectedRowIndexes)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
            onReturn?()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// Table rows: tracks interleaved with unselectable disc group headers.
/// All external index semantics (selection binding, onPlay, drag) stay in
/// *displayed*-track space; the coordinator's delegate methods translate.
enum TrackTableRow: Equatable {
    case header(String)
    case track(Int)   // index into the displayed track order

    static func build(tracks: [Song], headers: [Int: String]?) -> [TrackTableRow] {
        let plain = tracks.indices.map(TrackTableRow.track)
        guard let headers else { return plain }
        let discs = Set(tracks.map { $0.discNumber ?? 1 })
        guard discs.count > 1 else { return plain }
        var rows: [TrackTableRow] = []
        var current: Int?
        for (index, track) in tracks.enumerated() {
            let disc = track.discNumber ?? 1
            if disc != current {
                current = disc
                let title = headers[disc].map { "Disc \(disc) · \($0)" } ?? "Disc \(disc)"
                rows.append(.header(title))
            }
            rows.append(.track(index))
        }
        return rows
    }
}

/// AppKit `NSTableView`-backed track list — the single track view used across the
/// app — giving the behaviors SwiftUI can't combine: **double-click-to-play**,
/// reliable multi-selection, click-to-sort headers, drag-to-playlist, a
/// now-playing indicator and a favorite column.
struct MusicTrackTable: NSViewRepresentable {
    var tracks: [Song]
    var sortable: Bool = true
    /// When set, the sort key/direction persist to UserDefaults under this
    /// name and are restored on creation (one slot per view kind).
    var sortAutosaveKey: String?
    /// When set, the scroll offset persists under this name and is restored
    /// once the first rows arrive. Only for views whose content is stable
    /// across launches (Songs/Favorites/browser) — content-specific views
    /// (album detail, search) would restore a stranger's offset.
    var scrollAutosaveKey: String?
    /// Content columns to show, in order. Caller decides explicitly.
    var columns: [TrackColumn]
    /// Disc → subtitle; non-nil opts into disc group headers on multi-disc
    /// content (album page). Headers appear only in disc order — the natural
    /// order or an ascending # sort — since other sorts interleave discs.
    var discHeaders: [Int: String]?
    /// Order-stable rendering of `discHeaders` for the reload signature.
    var discHeadersSignature: String? {
        discHeaders.map { headers in
            headers.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "|")
        }
    }
    var nowPlayingID: String?
    var isPlaying = false
    /// Show every row at once and leave scrolling to the page around the table.
    var fitsContent = false
    /// Star state as data (`LibraryModel.starSignature`): `isFavorite` runs
    /// after body evaluation, invisible to @Observable — this re-renders.
    var starSignature: Int = 0
    @Binding var selection: Set<Int>          // indices into the *displayed* order
    var isFavorite: (Song) -> Bool
    var onPlay: ([Song], Int) -> Void          // displayed order + start index
    var onPlayNext: (Song) -> Void             // ⌥-double-click: queue as next
    var onToggleFavorite: (Song) -> Void
    var makeMenu: ([Song], IndexSet) -> NSMenu?  // displayed order + selected indices

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    // @MainActor matches reality (AppKit calls the delegate/datasource and
    // action selectors on the main thread) and lets the compiler verify the
    // AppKit calls inside.
    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: MusicTrackTable
        weak var table: NSTableView?
        var updatingSelection = false
        /// Set while makeNSView applies the persisted sort, so the delegate
        /// callback doesn't clear the selection binding mid view-update.
        var restoringSort = false
        private(set) var displayed: [Song] = []
        private var sortKey: String?
        private var ascending = true
        private var signature: [String] = []
        // Scroll persistence (see TrackTablePersistence.swift). The
        // selector-based observer is auto-unregistered on dealloc.
        var scrollRestored = false
        var pendingScrollSave: DispatchWorkItem?

        private(set) var rows: [TrackTableRow] = []

        init(_ parent: MusicTrackTable) { self.parent = parent }

        /// Recompute the displayed (optionally sorted) order and reload.
        func rebuild() {
            displayed = sortedTracks()
            rows = TrackTableRow.build(tracks: displayed, headers: activeDiscHeaders)
            table?.reloadData()
        }

        func reloadIfNeeded() {
            var sig = parent.tracks.map(\.id)
            sig.append("sort:\(sortKey ?? "")\(ascending)")
            sig.append("np:\(parent.nowPlayingID ?? "")\(parent.isPlaying)")
            sig.append("discs:" + (parent.discHeadersSignature ?? "off"))
            sig.append("stars:\(parent.starSignature)")
            sig.append(contentsOf: parent.tracks.map { parent.isFavorite($0) ? "1" : "0" })
            guard sig != signature else { return }
            signature = sig
            rebuild()
        }

        /// Headers require disc order: no user sort, or the disc-aware # sort
        /// ascending. Any other sort interleaves discs — headers withdraw.
        private var activeDiscHeaders: [Int: String]? {
            guard let headers = parent.discHeaders else { return nil }
            switch sortKey {
            case nil: return headers
            case "number": return ascending ? headers : nil
            default: return nil
            }
        }

        /// The displayed-track index at a table row (nil for a disc header).
        func trackIndex(atRow row: Int) -> Int? {
            guard rows.indices.contains(row), case let .track(index) = rows[row] else { return nil }
            return index
        }

        func tableRows(forTrackIndices indices: Set<Int>) -> IndexSet {
            IndexSet(indices.compactMap { rows.firstIndex(of: .track($0)) })
        }

        func menuForSelection(_ selectedRows: IndexSet) -> NSMenu? {
            parent.makeMenu(displayed, IndexSet(selectedRows.compactMap { trackIndex(atRow: $0) }))
        }

        private func sortedTracks() -> [Song] {
            guard let key = sortKey else { return parent.tracks }
            let asc = ascending
            func text(_ lhs: String?, _ rhs: String?) -> Bool {
                (lhs ?? "").localizedCaseInsensitiveCompare(rhs ?? "") == .orderedAscending
            }
            return parent.tracks.sorted { lhs, rhs in
                let result: Bool
                switch key {
                case "number":  // disc-aware track order
                    result = (lhs.discNumber ?? 1, lhs.track ?? 0)
                        < (rhs.discNumber ?? 1, rhs.track ?? 0)
                case "artist": result = text(lhs.artist, rhs.artist)
                case "album": result = text(lhs.album, rhs.album)
                case "genre": result = text(lhs.displayGenre, rhs.displayGenre)
                case "quality": result = lhs.qualityRank < rhs.qualityRank
                case "plays": result = (lhs.playCount ?? 0) < (rhs.playCount ?? 0)
                case "time": result = (lhs.duration ?? 0) < (rhs.duration ?? 0)
                default: result = text(lhs.title, rhs.title)
                }
                return asc ? result : !result
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            trackIndex(atRow: row) == nil ? NSTableRowView() : TrackRowView()
        }

        func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
            trackIndex(atRow: row) == nil
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            trackIndex(atRow: row) != nil
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            if let descriptor = tableView.sortDescriptors.first {
                sortKey = descriptor.key
                ascending = descriptor.ascending
            } else {
                sortKey = nil
            }
            persistSort(key: sortKey, ascending: ascending)
            signature = [] // force rebuild
            reloadIfNeeded()
            guard !restoringSort else { return }
            parent.selection = []
            tableView.deselectAll(nil)
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard let index = trackIndex(atRow: row),
                  let data = try? JSONEncoder().encode(DraggedTrack(songId: displayed[index].id,
                                                                    index: index,
                                                                    song: displayed[index]))
            else { return nil }
            let item = NSPasteboardItem()
            item.setData(data, forType: NSPasteboard.PasteboardType(UTType.json.identifier))
            return item
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let index = trackIndex(atRow: row) else {
                // Group rows get a single full-width view (tableColumn is nil).
                if case let .header(title) = rows[row] { return discHeaderCell(title) }
                return nil
            }
            guard let id = tableColumn?.identifier.rawValue else { return nil }
            let song = displayed[index]

            switch id {
            case "indicator":
                return indicatorCell(for: song)
            case "number" where song.id == parent.nowPlayingID:
                // The # column doubles as the now-playing column.
                return indicatorCell(for: song)
            case "quality":
                guard let label = song.formatLabel else { return NSTableCellView() }
                return QualityBadgeCell(text: label, isHiRes: song.isHiRes)
            case "fav":
                return favoriteCell(for: song, trackIndex: index)
            default:
                return textCell(id: id, song: song)
            }
        }

        @MainActor private func discHeaderCell(_ title: String) -> NSTableCellView {
            let label = NSTextField(labelWithString: title)
            label.font = .geist(12, .medium)
            label.textColor = Palette.ink2
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            let cell = NSTableCellView()
            cell.textField = label
            cell.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
                label.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -8),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        @MainActor private func indicatorCell(for song: Song) -> NSTableCellView {
            song.id == parent.nowPlayingID ? NowPlayingIndicatorCell(isPlaying: parent.isPlaying) : NSTableCellView()
        }

        @MainActor private func favoriteCell(for song: Song, trackIndex: Int) -> NSTableCellView {
            let cell = NSTableCellView()
            let btn = NSButton()
            btn.isBordered = false
            btn.imagePosition = .imageOnly
            btn.image = NSImage(systemSymbolName: parent.isFavorite(song) ? "star.fill" : "star",
                                accessibilityDescription: "Favorite")
            btn.setAccessibilityLabel(parent.isFavorite(song) ? "Remove from Favorites" : "Add to Favorites")
            btn.contentTintColor = parent.isFavorite(song) ? Palette.ink : Palette.outline.withAlphaComponent(0.6)
            btn.tag = trackIndex
            btn.target = self
            btn.action = #selector(favoriteClicked(_:))
            btn.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(btn)
            NSLayoutConstraint.activate([
                btn.centerXAnchor.constraint(equalTo: cell.centerXAnchor),
                btn.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        @MainActor private func textCell(id: String, song: Song) -> NSTableCellView {
            let column = TrackColumn(rawValue: id)
            let label = NSTextField(labelWithString: column?.text(of: song) ?? "")
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            let cell = NSTableCellView()
            cell.textField = label
            switch column {
            case .title:
                label.font = .geist(13)
                label.textColor = song.id == parent.nowPlayingID ? Palette.pulse : Palette.ink
            case .number, .plays, .time:
                label.font = .geistMono(12)
                label.textColor = Palette.ink3
            default:
                label.font = .geist(13)
                label.textColor = Palette.ink2
            }
            label.alignment = column?.alignment ?? .left
            cell.addSubview(label)
            let inset = TrackTableMetrics.cellInset
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: inset),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -inset),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !updatingSelection, let table else { return }
            parent.selection = Set(table.selectedRowIndexes.compactMap { trackIndex(atRow: $0) })
        }

        @objc func doubleClicked() {
            guard let table, let index = trackIndex(atRow: table.clickedRow) else { return }
            // ⌥-double-click queues the track next instead of playing it.
            if NSApp.currentEvent?.modifierFlags.contains(.option) == true {
                parent.onPlayNext(displayed[index])
            } else {
                parent.onPlay(displayed, index)
            }
        }

        @objc func favoriteClicked(_ sender: NSButton) {
            guard displayed.indices.contains(sender.tag) else { return }
            parent.onToggleFavorite(displayed[sender.tag])
        }

        func playSelected() {
            guard let row = table?.selectedRowIndexes.min(),
                  let index = trackIndex(atRow: row) else { return }
            parent.onPlay(displayed, index)
        }
    }
}

// MARK: - View lifecycle

extension MusicTrackTable {
    func makeNSView(context: Context) -> NSScrollView {
        let table = InnerTableView()
        table.style = .fullWidth
        table.backgroundColor = .clear
        table.rowHeight = TrackTableMetrics.rowHeight
        table.headerView = TrackHeaderView(frame: NSRect(x: 0, y: 0, width: 0,
                                                         height: TrackTableMetrics.headerHeight))
        table.cornerView = nil
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClicked)
        table.contextMenuProvider = { context.coordinator.menuForSelection($0) }
        table.selectableRow = { context.coordinator.trackIndex(atRow: $0) != nil }
        table.onReturn = { context.coordinator.playSelected() }
        table.setDraggingSourceOperationMask([.copy], forLocal: true)
        addColumns(to: table)

        // Restore a persisted sort — only for a column that still exists.
        if sortable, let descriptor = context.coordinator.persistedSortDescriptor(),
           table.tableColumns.contains(where: { $0.identifier.rawValue == descriptor.key }) {
            context.coordinator.restoringSort = true
            table.sortDescriptors = [descriptor]
            context.coordinator.restoringSort = false
        }

        let scroll = TrackScrollView()
        scroll.passesScrolling = fitsContent
        scroll.documentView = table
        scroll.hasVerticalScroller = !fitsContent
        if fitsContent {
            scroll.automaticallyAdjustsContentInsets = false
            scroll.verticalScrollElasticity = .none
        }
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        context.coordinator.table = table
        context.coordinator.rebuild()
        if scrollAutosaveKey != nil {
            context.coordinator.observeScroll(of: scroll)
        }
        return scroll
    }

    private func addColumns(to table: NSTableView) {
        func addColumn(_ id: String, _ title: String, width: CGFloat, min: CGFloat, max: CGFloat,
                       sortKey: String? = nil, alignment: NSTextAlignment = .left) {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = title
            col.width = width
            col.minWidth = min
            col.maxWidth = max
            // Match the header's alignment to the cell content (e.g.
            // right-aligned Time, centered #).
            col.headerCell.alignment = alignment
            if sortable, let sortKey {
                col.sortDescriptorPrototype = NSSortDescriptor(key: sortKey, ascending: true)
            }
            table.addTableColumn(col)
        }
        // With a track-number column, the # cell itself hosts the indicator on
        // the playing row — no separate indicator column.
        if !columns.contains(.number) {
            addColumn("indicator", "", width: 22, min: 22, max: 22)
        }
        for column in columns {
            let widths = column.widths
            addColumn(column.id, column.header, width: widths.initial, min: widths.min, max: widths.max,
                      sortKey: column.id, alignment: column.alignment)
        }
        addColumn("fav", "", width: 32, min: 32, max: 32)
        // Flexible columns absorb extra width so rows fill edge-to-edge.
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard fitsContent else { return nil }
        let rows = TrackTableRow.build(tracks: tracks, headers: discHeaders).count
        return CGSize(width: proposal.replacingUnspecifiedDimensions().width,
                      height: TrackTableMetrics.headerHeight + CGFloat(rows) * TrackTableMetrics.rowHeight)
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let table = scroll.documentView as? InnerTableView else { return }
        table.contextMenuProvider = { context.coordinator.menuForSelection($0) }
        context.coordinator.reloadIfNeeded()
        context.coordinator.restoreScrollIfReady(scroll)

        let want = context.coordinator.tableRows(
            forTrackIndices: selection.filter { context.coordinator.displayed.indices.contains($0) })
        if table.selectedRowIndexes != want {
            context.coordinator.updatingSelection = true
            table.selectRowIndexes(want, byExtendingSelection: false)
            context.coordinator.updatingSelection = false
        }
    }
}
