import AppKit
import SwiftUI

/// The app's own look, used for content: pages, songs, queue and player. The
/// frame around it (sidebar, toolbar, menus, Settings) stays the system's,
/// with `AccentColor` as its one color.
enum Palette {
    /// Backgrounds, from the page up to hovered and selected surfaces.
    static let page = dynamic(dark: 0x0A0A0A, light: 0xFAFAFA)
    static let raised = dynamic(dark: 0x141414, light: 0xFFFFFF)
    static let hover = dynamic(dark: 0x1E1E1E, light: 0xF2F2F2)
    static let selected = dynamic(dark: 0x292929, light: 0xE8E8E8)
    static let hairline = dynamic(dark: 0xFFFFFF, light: 0x000000, alpha: 0.08)
    static let outline = dynamic(dark: 0x666666, light: 0x8F8F8F)

    /// Text and icons, from primary to least important.
    static let ink = dynamic(dark: 0xF2F2F2, light: 0x111111)
    static let ink2 = dynamic(dark: 0xBBBBBB, light: 0x555555)
    static let ink3 = dynamic(dark: 0x8A8A8A, light: 0x6A6A6A)
    /// On top of an `ink` fill.
    static let inkInverse = dynamic(dark: 0x0A0A0A, light: 0xFAFAFA)

    /// Means "playing", and nothing else.
    static let pulse = dynamic(dark: 0x8DE92B, light: 0x3B7D05)
    static let onPulse = dynamic(dark: 0x0A0A0A, light: 0xFFFFFF)
    /// Marks audio beyond CD resolution.
    static let hiRes = dynamic(dark: 0xF5A524, light: 0xA65F00)

    /// What went wrong.
    static let danger = dynamic(dark: 0xFF6B6B, light: 0xC42B2B)

    private static func dynamic(dark: Int, light: Int, alpha: CGFloat = 1) -> NSColor {
        func color(_ hex: Int) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
        }
        let (dark, light) = (color(dark), color(light))
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}

extension ShapeStyle where Self == Color {
    static var page: Color { Color(nsColor: Palette.page) }
    static var raised: Color { Color(nsColor: Palette.raised) }
    static var hover: Color { Color(nsColor: Palette.hover) }
    static var selected: Color { Color(nsColor: Palette.selected) }
    /// Slider tracks, badges and lit buttons: `selected`, but on glass, too.
    static var well: Color { .primary.opacity(0.12) }
    static var hairline: Color { Color(nsColor: Palette.hairline) }
    static var outline: Color { Color(nsColor: Palette.outline) }
    static var ink: Color { Color(nsColor: Palette.ink) }
    static var ink2: Color { Color(nsColor: Palette.ink2) }
    static var ink3: Color { Color(nsColor: Palette.ink3) }
    static var inkInverse: Color { Color(nsColor: Palette.inkInverse) }
    static var pulse: Color { Color(nsColor: Palette.pulse) }
    static var onPulse: Color { Color(nsColor: Palette.onPulse) }
    static var hiRes: Color { Color(nsColor: Palette.hiRes) }
    static var danger: Color { Color(nsColor: Palette.danger) }
}

/// The two weights the design uses, as the bundled fonts' instance names.
enum GeistWeight: String { case regular = "Regular", medium = "Medium" }

extension Font {
    static func geist(_ size: CGFloat, _ weight: GeistWeight = .regular) -> Font {
        .custom("Geist-\(weight.rawValue)", size: size)
    }
    /// For numbers and technical labels.
    static func geistMono(_ size: CGFloat, _ weight: GeistWeight = .regular) -> Font {
        .custom("GeistMono-\(weight.rawValue)", size: size)
    }
}

extension NSFont {
    static func geist(_ size: CGFloat, _ weight: GeistWeight = .regular) -> NSFont {
        NSFont(name: "Geist-\(weight.rawValue)", size: size) ?? .systemFont(ofSize: size)
    }
    static func geistMono(_ size: CGFloat, _ weight: GeistWeight = .regular) -> NSFont {
        NSFont(name: "GeistMono-\(weight.rawValue)", size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }
}

// MARK: - Small shared parts

/// Small spaced-out capitals above a group.
struct Eyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.geistMono(11, .medium)).kerning(0.9).textCase(.uppercase)
            .foregroundStyle(.ink3)
    }
}

/// Above a group of albums or songs on a page.
struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.geist(18, .medium)).kerning(-0.2)
            .foregroundStyle(.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A page's own name, large where it fits on one line.
struct PageTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text).font(.geist(44, .medium)).kerning(-1.1).lineLimit(1)
            Text(text).font(.geist(28, .medium)).kerning(-0.5).lineLimit(3)
        }
        .foregroundStyle(.ink)
        .textSelection(.enabled)
        .accessibilityAddTraits(.isHeader)
    }
}

/// "FLAC", "24/96": a small technical label.
struct Badge: View {
    let text: String
    var isHiRes = false
    /// To go beside a song's title.
    var isSmall = false

    var body: some View {
        Text(text)
            .font(.geistMono(isSmall ? 9 : 10, .medium)).kerning(isSmall ? 0.4 : 0.6)
            .foregroundStyle(isHiRes ? .hiRes : .ink2)
            .padding(.horizontal, isSmall ? 4 : 6)
            .frame(height: isSmall ? 14 : 20)
            .background(isHiRes ? .hiRes.opacity(0.16) : .well, in: RoundedRectangle(cornerRadius: isSmall ? 3 : 4))
    }
}

/// Capsule button for page actions.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case filled, outlined, playing }
    var kind: Kind = .outlined
    /// As tall as a text field and as wide as there is room.
    var isWide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.geist(13, .medium))
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .frame(maxWidth: isWide ? .infinity : nil)
            .frame(height: isWide ? 36 : 28)
            .background(background, in: Capsule())
            .overlay { if kind == .outlined { Capsule().strokeBorder(.outline) } }
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
    }

    private var foreground: Color {
        switch kind {
        case .filled: .inkInverse
        case .outlined: .ink
        case .playing: .onPulse
        }
    }

    private var background: Color {
        switch kind {
        case .filled: .ink
        case .outlined: .clear
        case .playing: .pulse
        }
    }
}

/// Text and chevron, for a pill that opens a menu or popover.
struct PillMenuLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 6) {
            Text(text).lineLimit(1).frame(maxWidth: 160).fixedSize()
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
        }
    }
}

/// Borderless symbol with a soft highlight on hover.
struct IconButtonStyle: ButtonStyle {
    var isOn = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 13))
            .frame(width: 28, height: 28)
            .modifier(SoftHighlight(isOn: isOn, isPressed: configuration.isPressed))
    }
}

/// The same for a button with a name.
struct QuietButtonStyle: ButtonStyle {
    static let inset: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.geist(12))
            .padding(.horizontal, Self.inset)
            .frame(height: 28)
            .modifier(SoftHighlight(isPressed: configuration.isPressed))
    }
}

private struct SoftHighlight: ViewModifier {
    var isOn = false
    let isPressed: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isOn || hovering ? .ink : .ink2)
            .background(hovering || isOn ? .well : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(RoundedRectangle(cornerRadius: 6))
            .opacity(isEnabled ? (isPressed ? 0.7 : 1) : 0.35)
            .onHover { hovering = $0 && isEnabled }
    }
}
