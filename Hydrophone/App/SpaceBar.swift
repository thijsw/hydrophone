import AppKit

/// Makes Space play and pause wherever a list has the focus, which is most of
/// the time: a table keeps the key to itself, so the menu's shortcut never
/// sees it. Text fields and buttons keep theirs.
@MainActor
enum SpaceBar {
    static func handOverToMenu() {
        // For the life of the app, so the monitor is never removed.
        _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { isHandled(event) } ? nil : event
        }
    }

    private static func isHandled(_ event: NSEvent) -> Bool {
        guard event.charactersIgnoringModifiers == " ",
              event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              event.window?.firstResponder is NSTableView,
              event.window?.attachedSheet == nil else { return false }
        // Held down, it would keep switching.
        return event.isARepeat || NSApp.mainMenu?.performKeyEquivalent(with: event) == true
    }
}
