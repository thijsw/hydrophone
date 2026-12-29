import AppKit
import SwiftUI

/// Puts a view at the trailing end of the window's title bar, `width` wide; the
/// toolbar keeps to what is left of it. Views in the window itself can reach up
/// under the title bar, but don't get any clicks there.
///
/// Attach with `.background(TitlebarAccessory(…))`. No width takes it away.
/// The content is set once, so it has to observe what it shows.
struct TitlebarAccessory<Content: View>: NSViewRepresentable {
    var width: Double?
    @ViewBuilder var content: Content

    func makeNSView(context: Context) -> NSView { Anchor(content: content) }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? Anchor)?.show(width: width)
    }

    /// Adds the accessory to whichever window it is in.
    private final class Anchor: NSView {
        private let hosting: NSHostingView<Content>
        private let accessory = NSTitlebarAccessoryViewController()
        private var isShown = false

        init(content: Content) {
            hosting = NSHostingView(rootView: content)
            super.init(frame: .zero)
            hosting.sizingOptions = []
            accessory.view = hosting
            accessory.layoutAttribute = .trailing
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        func show(width: Double?) {
            if let width, hosting.frame.width != width { hosting.setFrameSize(NSSize(width: width, height: 52)) }
            isShown = width != nil
            place(in: window)
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            place(in: newWindow)
        }

        private func place(in window: NSWindow?) {
            let target = isShown ? window : nil
            guard accessory.view.window !== target || accessory.parent == nil else { return }
            accessory.removeFromParent()
            target?.addTitlebarAccessoryViewController(accessory)
        }
    }
}
