import SwiftUI

extension Binding where Value == String? {
    /// Bridges a scroll id kept in the user defaults under `key` to the
    /// optional binding `.scrollPosition(id:)` wants. Not `@AppStorage`: that
    /// redraws the page each time another row reaches the top. Views persist scroll (not `@State`)
    /// when opening an album replaces them in the detail column, so Back can
    /// land on the same spot.
    ///
    /// The stored id is a **one-shot restore target, not a live mirror**:
    /// `get` serves it only until the first user scroll writes back
    /// (`consumed` flips), then returns nil for the rest of the view's life.
    /// `.scrollPosition` re-asserts whatever target its binding reports each
    /// time the view updates — mid-scroll that re-assertion snaps the
    /// current top item flush to the anchor, a visible ~half-row skip once
    /// per scroll settle (window-width dependent; present since scroll
    /// persistence shipped 2026-07-18, diagnosed 2026-07-29). A nil target
    /// re-asserts nothing, so consuming the restore makes the snap
    /// impossible while writes keep recording for the next restore.
    ///
    /// Rules shared by every adopter:
    /// - ids in `topIDs` read as nil: they're what's reported while the
    ///   view's header is visible, and restoring to them would scroll the
    ///   header off — the top stays the top.
    /// - `scope` namespaces the stored value as `"scope|id"` for views
    ///   reused across content (the artist page): another scope's memory
    ///   reads as nil, so switching content starts at the top and only Back
    ///   restores.
    @MainActor
    static func scrollMemory(key: String,
                             consumed: Binding<Bool>,
                             scope: String? = nil,
                             topIDs: @escaping @MainActor @Sendable () -> Set<String> = { [] }) -> Binding<String?> {
        Binding<String?>(
            get: {
                guard !consumed.wrappedValue,
                      var stored = UserDefaults.standard.string(forKey: key) else { return nil }
                if let scope {
                    let parts = stored.split(separator: "|", maxSplits: 1).map(String.init)
                    guard parts.count == 2, parts[0] == scope else { return nil }
                    stored = parts[1]
                }
                return topIDs().contains(stored) ? nil : stored
            },
            set: { id in
                consumed.wrappedValue = true
                UserDefaults.standard.set(id.map { id in scope.map { "\($0)|\(id)" } ?? id }, forKey: key)
            }
        )
    }
}
