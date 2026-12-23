import AppKit

// Supporting AppKit pieces for `MusicTrackTable`: the closure-driven menu item
// used by its context menus and the custom row, header and cell views.

/// An `NSMenuItem` that runs a Swift closure, so context menus can be built inline.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(title: String, enabled: Bool = true, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        isEnabled = enabled
    }
    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) not supported") }
    @objc private func run() { handler() }
}

/// The one row metric every track list shares.
enum TrackTableMetrics {
    static let rowHeight: CGFloat = 36
    static let headerHeight: CGFloat = 28
    static let cellInset: CGFloat = 6
}

/// Rounded neutral selection. It reports a normal (not emphasized) background,
/// so cells keep their own colors on it.
final class TrackRowView: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        guard isSelected else { return }
        Palette.selected.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 0.5), xRadius: 6, yRadius: 6).fill()
    }
}

/// Column titles as small capitals over a hairline, without the system's
/// header material.
final class TrackHeaderView: NSTableHeaderView {
    override func draw(_ dirtyRect: NSRect) {
        guard let tableView else { return }
        let sort = tableView.sortDescriptors.first
        for (index, column) in tableView.tableColumns.enumerated() where !column.title.isEmpty {
            var title = column.title.uppercased()
            if let sort, sort.key == column.identifier.rawValue { title += sort.ascending ? " ↑" : " ↓" }
            let style = NSMutableParagraphStyle()
            style.alignment = column.headerCell.alignment
            style.lineBreakMode = .byTruncatingTail
            let text = NSAttributedString(string: title, attributes: [
                .font: NSFont.geistMono(11, .medium), .kern: 0.9,
                .foregroundColor: Palette.ink3, .paragraphStyle: style
            ])
            var rect = headerRect(ofColumn: index).insetBy(dx: TrackTableMetrics.cellInset, dy: 0)
            let height = text.size().height
            rect.origin.y += (rect.height - height) / 2
            rect.size.height = height
            text.draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
        Palette.hairline.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }
}

final class TrackScrollView: NSScrollView {
    /// Leave scrolling to the page around the table.
    var passesScrolling = false

    override func scrollWheel(with event: NSEvent) {
        if passesScrolling { nextResponder?.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }

    /// Columns start at their preferred widths, which can be more than there
    /// is; column autoresizing only follows later changes.
    override func layout() {
        super.layout()
        if let table = documentView as? NSTableView, table.frame.width > contentSize.width + 1 {
            table.sizeToFit()
        }
    }
}

/// Cell for the Quality column: "FLAC", "24/96", "320 kbps".
final class QualityBadgeCell: NSTableCellView {
    init(text: String, isHiRes: Bool) {
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: text)
        label.font = .geistMono(11)
        label.textColor = isHiRes ? Palette.hiRes : Palette.ink3
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TrackTableMetrics.cellInset),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor,
                                            constant: -TrackTableMetrics.cellInset),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
}

/// Marks the current track: three bars that move while it plays.
final class NowPlayingIndicatorCell: NSTableCellView {
    private static let size = NSSize(width: 14, height: 12)
    private let bars = (0..<3).map { _ in CALayer() }
    private let isPlaying: Bool

    init(isPlaying: Bool) {
        self.isPlaying = isPlaying
        super.init(frame: .zero)
        wantsLayer = true
        for bar in bars {
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            bar.cornerRadius = 1
            layer?.addSublayer(bar)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(isPlaying ? "Now playing" : "Paused")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let origin = NSPoint(x: bounds.midX - Self.size.width / 2, y: bounds.midY - Self.size.height / 2)
        for (index, bar) in bars.enumerated() {
            let height = Self.size.height * [0.45, 1, 0.65][index]
            bar.bounds = CGRect(x: 0, y: 0, width: 3.5, height: height)
            bar.position = CGPoint(x: origin.x + 1.75 + CGFloat(index) * 5.25, y: origin.y)
        }
        CATransaction.commit()
    }

    override func updateLayer() {
        // Resolved here, so it follows a switch between light and dark.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for bar in bars { bar.backgroundColor = Palette.pulse.cgColor }
        }
    }
    override var wantsUpdateLayer: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, isPlaying,
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        for (index, bar) in bars.enumerated() {
            let animation = CABasicAnimation(keyPath: "transform.scale.y")
            animation.fromValue = 0.35
            animation.toValue = 1
            animation.duration = 0.9
            animation.timeOffset = [0.3, 0.6, 0][index]
            animation.autoreverses = true
            animation.repeatCount = .infinity
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            bar.add(animation, forKey: "level")
        }
    }
}
