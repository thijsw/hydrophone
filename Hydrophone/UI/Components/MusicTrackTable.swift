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
    case header(DiscHeader)
    case track(Int)   // index into the displayed track order

    var height: CGFloat {
        switch self {
        case .header: TrackTableMetrics.discHeaderHeight
        case .track: TrackTableMetrics.rowHeight
        }
    }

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
                rows.append(.header(DiscHeader(disc: disc, subtitle: headers[disc])))
            }
            rows.append(.track(index))
        }
        return rows
    }
}

/// What a disc's header says.
struct DiscHeader: Equatable {
    let disc: Int
    var subtitle: String?
}

/// What decides the rows and their order. Comparing is quick while the
/// caller passes the same array.
private struct TrackTableContents: Equatable {
    let tracks: [Song]
    let discHeaders: [Int: String]?
    let sortColumn: TrackColumn?
    let ascending: Bool
}

/// What only changes how rows look.
private struct TrackTableMarks: Equatable {
    let nowPlayingID: String?
    let isPlaying: Bool
    let starSignature: Int
}

/// AppKit `NSTableView`-backed track list — the single track view used across the
/// app — giving the behaviors SwiftUI can't combine: **double-click-to-play**,
/// reliable multi-selection, click-to-sort headers, drag-to-playlist, a
/// now-playing indicator and a star column.
struct MusicTrackTable: NSViewRepresentable {
    var tracks: [Song]
    var sortable: Bool = true
    /// When set, the sort key/direction persist to UserDefaults under this
    /// name and are restored on creation (one slot per view kind).
    var sortAutosaveKey: String?
    /// Sort to start with while none is persisted.
    var initialSort: TrackColumn?
    /// When set, the scroll offset persists under this name and is restored
    /// once the first rows arrive. Only for views whose content is stable
    /// across launches (Songs, Starred) — content-specific views
    /// (album detail, search) would restore a stranger's offset.
    var scrollAutosaveKey: String?
    /// Content columns to show, in order. Caller decides explicitly.
    var columns: [TrackColumn]
    /// Disc → subtitle; non-nil opts into disc group headers on multi-disc
    /// content (album page). Headers appear only in disc order — the natural
    /// order or an ascending # sort — since other sorts interleave discs.
    var discHeaders: [Int: String]?
    var nowPlayingID: String?
    var isPlaying = false
    /// Show every row at once and leave scrolling to the page around the table.
    var fitsContent = false
    /// Star state as data (`LibraryModel.starSignature`): `isStarred` runs
    /// after body evaluation, invisible to @Observable — this re-renders.
    var starSignature: Int = 0
    @Binding var selection: Set<Int>          // indices into the *displayed* order
    /// The selected songs, whenever they change.
    var onSelectionChange: ([Song]) -> Void = { _ in }
    var isStarred: (Song) -> Bool
    var onPlay: ([Song], Int) -> Void          // displayed order + start index
    var onPlayNext: (Song) -> Void             // ⌥-double-click: queue as next
    var onToggleStar: (Song) -> Void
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
        private(set) var displayed: [Song] = []
        private var sortColumn: TrackColumn?
        private var ascending = true
        private var contents: TrackTableContents?
        private var marks: TrackTableMarks?
        // Scroll persistence (see TrackTablePersistence.swift). The
        // selector-based observer is auto-unregistered on dealloc.
        var scrollRestored = false
        var pendingScrollSave: DispatchWorkItem?

        private(set) var rows: [TrackTableRow] = []
        /// Of all rows together, for a table that shows them all.
        private(set) var rowsHeight: CGFloat = 0

        init(_ parent: MusicTrackTable) { self.parent = parent }

        func reloadIfNeeded() {
            let newContents = TrackTableContents(tracks: parent.tracks, discHeaders: parent.discHeaders,
                                                 sortColumn: sortColumn, ascending: ascending)
            let newMarks = TrackTableMarks(nowPlayingID: parent.nowPlayingID, isPlaying: parent.isPlaying,
                                           starSignature: parent.starSignature)
            let contentsChanged = newContents != contents
            guard contentsChanged || newMarks != marks else { return }
            (contents, marks) = (newContents, newMarks)
            if contentsChanged { rebuild() }
            table?.reloadData()
        }

        /// Recompute the displayed order, keeping the same songs selected.
        private func rebuild() {
            let selected = Set(parent.selection.compactMap { displayed.indices.contains($0) ? displayed[$0].id : nil })
            displayed = sortColumn?.sorted(parent.tracks, ascending: ascending) ?? parent.tracks
            rows = TrackTableRow.build(tracks: displayed, headers: activeDiscHeaders)
            let height = rows.reduce(0) { $0 + $1.height }
            if height != rowsHeight {
                rowsHeight = height
                // Sorting can add or remove disc headers without SwiftUI knowing.
                table?.enclosingScrollView?.invalidateIntrinsicContentSize()
            }
            guard !selected.isEmpty else { return }
            let selection = Set(displayed.indices.filter { selected.contains(displayed[$0].id) })
            // Not during the view update this runs in.
            DispatchQueue.main.async { self.select(selection) }
        }

        private func select(_ indices: Set<Int>) {
            parent.selection = indices
            parent.onSelectionChange(indices.sorted().compactMap {
                displayed.indices.contains($0) ? displayed[$0] : nil
            })
        }

        /// Headers require disc order: no user sort, or the disc-aware # sort
        /// ascending. Any other sort interleaves discs — headers withdraw.
        private var activeDiscHeaders: [Int: String]? {
            guard let headers = parent.discHeaders else { return nil }
            switch sortColumn {
            case nil: return headers
            case .number: return ascending ? headers : nil
            default: return nil
            }
        }

        /// The displayed-track index at a table row (nil for a disc header).
        func trackIndex(atRow row: Int) -> Int? {
            guard rows.indices.contains(row), case let .track(index) = rows[row] else { return nil }
            return index
        }

        func tableRows(forTrackIndices indices: Set<Int>) -> IndexSet {
            if rows.count == displayed.count { return IndexSet(indices) } // no headers in between
            return IndexSet(indices.compactMap { rows.firstIndex(of: .track($0)) })
        }

        func menuForSelection(_ selectedRows: IndexSet) -> NSMenu? {
            parent.makeMenu(displayed, IndexSet(selectedRows.compactMap { trackIndex(atRow: $0) }))
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
            // Not a group row: the system gives those a bar, bold text and
            // extra space of its own.
            if case let .header(header) = rows[row] { return DiscHeaderRowView(header) }
            return TrackRowView()
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { rows[row].height }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            trackIndex(atRow: row) != nil
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            let descriptor = tableView.sortDescriptors.first
            sortColumn = descriptor?.key.flatMap(TrackColumn.init(rawValue:))
            ascending = descriptor?.ascending ?? true
            persistSort(key: descriptor?.key, ascending: ascending)
            reloadIfNeeded()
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
            guard let id = tableColumn?.identifier.rawValue else { return nil }
            guard let index = trackIndex(atRow: row) else {
                return id == TrackColumn.title.id ? spokenHeader(atRow: row) : nil
            }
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
            case "star":
                return starCell(for: song, trackIndex: index)
            default:
                return textCell(id: id, song: song)
            }
        }

        /// VoiceOver reads a row's cells, not the row view that draws the header.
        @MainActor private func spokenHeader(atRow row: Int) -> NSView? {
            guard case let .header(header) = rows[row] else { return nil }
            let cell = NSTableCellView()
            cell.setAccessibilityElement(true)
            cell.setAccessibilityRole(.staticText)
            cell.setAccessibilityLabel(["Disc \(header.disc)", header.subtitle].compactMap(\.self)
                .joined(separator: ", "))
            return cell
        }

        @MainActor private func indicatorCell(for song: Song) -> NSTableCellView {
            song.id == parent.nowPlayingID ? NowPlayingIndicatorCell(isPlaying: parent.isPlaying) : NSTableCellView()
        }

        @MainActor private func starCell(for song: Song, trackIndex: Int) -> NSTableCellView {
            let cell = NSTableCellView()
            let btn = NSButton()
            btn.isBordered = false
            btn.imagePosition = .imageOnly
            btn.image = NSImage(systemSymbolName: parent.isStarred(song) ? "star.fill" : "star",
                                accessibilityDescription: "Star")
            btn.setAccessibilityLabel(parent.isStarred(song) ? "Unstar" : "Star")
            btn.contentTintColor = parent.isStarred(song) ? Palette.ink : Palette.outline.withAlphaComponent(0.6)
            btn.tag = trackIndex
            btn.target = self
            btn.action = #selector(starClicked(_:))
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
            case .number, .year, .plays, .time:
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
            select(Set(table.selectedRowIndexes.compactMap { trackIndex(atRow: $0) }))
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

        @objc func starClicked(_ sender: NSButton) {
            guard displayed.indices.contains(sender.tag) else { return }
            parent.onToggleStar(displayed[sender.tag])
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
        context.coordinator.table = table
        let persisted = context.coordinator.persistedSortDescriptor().flatMap { descriptor in
            table.tableColumns.contains { $0.identifier.rawValue == descriptor.key } ? descriptor : nil
        }
        let initial = initialSort.map { NSSortDescriptor(key: $0.rawValue, ascending: true) }
        if sortable, let descriptor = persisted ?? initial { table.sortDescriptors = [descriptor] }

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
        context.coordinator.reloadIfNeeded()
        scroll.onMoveToWindow = { [weak scroll, weak coordinator = context.coordinator] in
            if let scroll { coordinator?.restoreScrollIfReady(scroll) }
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
            // Names share the width; numbers and labels keep theirs.
            col.resizingMask = max < 1000 ? .userResizingMask : [.autoresizingMask, .userResizingMask]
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
        addColumn("star", "", width: 32, min: 32, max: 32)
        // Flexible columns absorb extra width so rows fill edge-to-edge.
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard fitsContent else { return nil }
        return CGSize(width: proposal.replacingUnspecifiedDimensions().width,
                      height: TrackTableMetrics.headerHeight + context.coordinator.rowsHeight)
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
