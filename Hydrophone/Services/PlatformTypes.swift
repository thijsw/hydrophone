import SwiftUI

// What AppKit and UIKit each have their own version of, under one name.

#if os(macOS)
typealias PlatformImage = NSImage
typealias PlatformColor = NSColor

extension Image {
    init(platform image: PlatformImage) { self.init(nsImage: image) }
}

extension Color {
    init(platform color: PlatformColor) { self.init(nsColor: color) }
}

extension NSColor {
    convenience init(srgbRed red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1) {
        self.init(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    /// Follows the appearance it is drawn in.
    static func dynamic(dark: NSColor, light: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
}

extension NSImage {
    var bitmap: CGImage? { cgImage(forProposedRect: nil, context: nil, hints: nil) }
}
#else
typealias PlatformImage = UIImage
typealias PlatformColor = UIColor

extension Image {
    init(platform image: PlatformImage) { self.init(uiImage: image) }
}

extension Color {
    init(platform color: PlatformColor) { self.init(uiColor: color) }
}

extension UIColor {
    /// UIKit's plain RGB is sRGB.
    convenience init(srgbRed red: CGFloat, _ green: CGFloat, _ blue: CGFloat, alpha: CGFloat = 1) {
        self.init(red: red, green: green, blue: blue, alpha: alpha)
    }

    /// Follows the appearance it is drawn in.
    static func dynamic(dark: UIColor, light: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}

extension UIImage {
    /// As `NSImage` has it; the size is in pixels.
    convenience init(cgImage: CGImage, size: CGSize) {
        self.init(cgImage: cgImage)
    }

    var bitmap: CGImage? { cgImage }
}
#endif
