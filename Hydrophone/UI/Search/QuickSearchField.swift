import AppKit
import SwiftUI

/// The query field of quick search. AppKit's, because the arrows, Return and
/// Escape are for the list below, and → only once there's no text to its right.
struct QuickSearchField: NSViewRepresentable {
    @Binding var text: String
    let onMove: (Int) -> Void
    let onAction: (QuickSearch.Action) -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSTextField {
        let field = Field()
        field.delegate = context.coordinator
        field.onCommandReturn = { [weak coordinator = context.coordinator] in coordinator?.parent.onAction(.enqueue) }
        field.placeholderAttributedString = NSAttributedString(
            string: "Search, or type a command",
            attributes: [.font: NSFont.geist(18), .foregroundColor: Palette.ink3])
        field.setAccessibilityLabel("Search music, playlists and commands")
        field.font = .geist(18)
        field.textColor = Palette.ink
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.cell?.isScrollable = true
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: QuickSearchField
        init(_ parent: QuickSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.insertNewline(_:)): parent.onAction(.play)
            case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)): parent.onAction(.playNext)
            case #selector(NSResponder.cancelOperation(_:)): parent.onClose()
            case #selector(NSResponder.moveRight(_:))
                where textView.selectedRange() == NSRange(location: textView.string.utf16.count, length: 0):
                parent.onAction(.open)
            default: return false
            }
            return true
        }
    }

    /// Takes the focus when it appears, and ⌘↩, which isn't a text command.
    private final class Field: NSTextField {
        var onCommandReturn: (() -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [self] in window?.makeFirstResponder(self) }
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
            guard event.keyCode == 36 || event.keyCode == 76, modifiers == .command, currentEditor() != nil else {
                return super.performKeyEquivalent(with: event)
            }
            onCommandReturn?()
            return true
        }
    }
}
