/// What the engine has been given to play, and where those entries sit in the
/// queue now. The engine pre-buffers a successor well before the boundary and
/// knows tracks only by token; the queue may be edited in between.
struct HandoffLedger {
    struct Entry {
        /// The engine's name for this hand-off. Never reused, so an event left
        /// over from an earlier timeline can't be mistaken for a current one.
        let token: Int
        /// Follows the entry through queue edits; nil once it's removed.
        var position: Int?
    }

    /// The playing entry, then whatever is pre-buffered behind it.
    private(set) var entries: [Entry] = []
    private var lastToken = 0
    /// The engine asked for a successor and was told there is none.
    private var toldNoMore = false

    mutating func clear() {
        entries = []
        toldNoMore = false
    }

    /// Record handing over the queue entry at `position`; returns its token.
    mutating func handOver(_ position: Int) -> Int {
        lastToken += 1
        entries.append(Entry(token: lastToken, position: position))
        return lastToken
    }

    mutating func noMore() { toldNoMore = true }

    /// Apply a queue edit's position transform (nil = removed).
    mutating func remap(_ transform: (Int) -> Int?) {
        for i in entries.indices { entries[i].position = entries[i].position.flatMap(transform) }
    }

    /// Whether the engine's idea of what comes next no longer matches the
    /// queue, given each position's rightful `successor`.
    func isOutdated(successor: (Int) -> Int?) -> Bool {
        let wrongSuccessor = zip(entries, entries.dropFirst()).contains { entry, next in
            next.position == nil || next.position != entry.position.flatMap(successor)
        }
        let successorAfterAll = toldNoMore && entries.last?.position.flatMap(successor) != nil
        return wrongSuccessor || successorAfterAll
    }

    /// The engine wants (or, after an invalidation, wants anew) a successor
    /// for `token`: forget any earlier answer. nil for an unknown token.
    mutating func reopen(after token: Int) -> Entry? {
        guard let anchor = entries.firstIndex(where: { $0.token == token }) else { return nil }
        entries.removeSubrange((anchor + 1)...)
        toldNoMore = false
        return entries[anchor]
    }

    /// Playback entered `token`: it becomes the playing entry. nil when that's
    /// no transition — a stale token, or the opening track announcing itself.
    mutating func enter(_ token: Int) -> Entry? {
        guard let entered = entries.firstIndex(where: { $0.token == token }), entered > 0 else { return nil }
        entries.removeFirst(entered)
        return entries[0]
    }
}
