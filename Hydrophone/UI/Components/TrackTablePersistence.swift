import AppKit

// Persistence for `MusicTrackTable`: the sort key/direction and (for stable
// library views) the scroll offset survive relaunches, keyed per view kind.

// MARK: - Sort persistence

extension MusicTrackTable.Coordinator {
    private var sortDefaultsKey: String? {
        parent.sortAutosaveKey.map { "trackSort.\($0)" }
    }

    func persistedSortDescriptor() -> NSSortDescriptor? {
        guard let key = sortDefaultsKey,
              let stored = UserDefaults.standard.string(forKey: key) else { return nil }
        let parts = stored.split(separator: "|")
        guard parts.count == 2 else { return nil }
        return NSSortDescriptor(key: String(parts[0]), ascending: parts[1] == "asc")
    }

    func persistSort(key sortKey: String?, ascending: Bool) {
        guard let key = sortDefaultsKey else { return }
        if let sortKey {
            UserDefaults.standard.set("\(sortKey)|\(ascending ? "asc" : "desc")", forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

// MARK: - Scroll persistence

extension MusicTrackTable.Coordinator {
    private var scrollDefaultsKey: String? {
        parent.scrollAutosaveKey.map { "trackScroll.\($0)" }
    }

    /// Debounced save of the scroll offset.
    @objc private func scrollBoundsChanged(_ note: Notification) {
        guard let key = scrollDefaultsKey,
              let clipView = note.object as? NSClipView else { return }
        let offset = clipView.bounds.origin.y
        pendingScrollSave?.cancel()
        let work = DispatchWorkItem { UserDefaults.standard.set(offset, forKey: key) }
        pendingScrollSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    /// Restore the persisted offset once, as soon as the first rows arrive
    /// (content loads async, so creation time is too early), and only then
    /// start saving, so the stored value isn't lost to loading. A table that
    /// fits its content is scrolled by the page around it.
    func restoreScrollIfReady(_ tableScroll: NSScrollView) {
        guard let key = scrollDefaultsKey, !scrollRestored, !displayed.isEmpty,
              let scroll = parent.fitsContent ? tableScroll.enclosingScrollView : tableScroll else { return }
        scrollRestored = true
        let saved = UserDefaults.standard.double(forKey: key)
        // The page only gets its height once SwiftUI has laid out the rows.
        DispatchQueue.main.async { [self] in
            scroll.layoutSubtreeIfNeeded()
            // A deeper offset than the content allows ends at the last rows.
            let maxOffset = max((scroll.documentView?.bounds.height ?? 0) - scroll.contentView.bounds.height, 0)
            if saved > 0 {
                scroll.contentView.scroll(to: NSPoint(x: 0, y: min(saved, maxOffset)))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            // Selector-based so no Sendable closure is needed (these post on
            // the main thread); it unregisters itself on deallocation.
            scroll.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrollBoundsChanged(_:)),
                                                   name: NSView.boundsDidChangeNotification,
                                                   object: scroll.contentView)
        }
    }
}
