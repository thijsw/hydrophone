import AppKit
import SwiftUI

/// Keeps the toolbar's search field from getting wider than `limit`, which
/// `.searchable` has no say over. Attach with `.background`.
struct SearchFieldWidth: NSViewRepresentable {
    /// `nil` is the system's own width.
    let limit: CGFloat?

    func makeNSView(context: Context) -> NSView { Limiter() }
    func updateNSView(_ nsView: NSView, context: Context) { (nsView as? Limiter)?.limit = limit }

    private final class Limiter: NSView {
        var limit: CGFloat? { didSet { if limit != oldValue { apply() } } }
        private var constraint: NSLayoutConstraint?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Defer: the toolbar gets its items after the content.
            DispatchQueue.main.async { [weak self] in self?.apply() }
        }

        private func apply() {
            guard let field = window?.toolbar?.items.lazy.compactMap({ $0 as? NSSearchToolbarItem }).first?.searchField
            else { return }
            if constraint?.firstItem !== field {
                constraint?.isActive = false
                constraint = field.widthAnchor.constraint(lessThanOrEqualToConstant: 0)
            }
            if let limit { constraint?.constant = limit }
            constraint?.isActive = limit != nil
        }
    }
}
