#if os(macOS)
import AppKit

extension ArtworkCache {
    /// The cover's characteristic color, for tinting the page around it. Asks
    /// for the size the album page shows: smaller cached variants can come from
    /// a track with artwork of its own.
    func tint(of album: Album) async -> NSColor? {
        await image(coverArt: album.coverArt, cacheKey: album.artworkKey, size: 480)?.characteristicColor
    }
}

extension NSImage {
    /// Average color, weighted towards the vivid parts: a plain average of a
    /// colorful cover is mud.
    var characteristicColor: NSColor? {
        let side = 24
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                      bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        var sum = (red: 0.0, green: 0.0, blue: 0.0, weight: 0.0)
        for pixel in 0..<(side * side) {
            let red = Double(bytes[pixel * 4]) / 255
            let green = Double(bytes[pixel * 4 + 1]) / 255
            let blue = Double(bytes[pixel * 4 + 2]) / 255
            let weight = max(red, green, blue) - min(red, green, blue) + 0.02
            sum.red += red * weight
            sum.green += green * weight
            sum.blue += blue * weight
            sum.weight += weight
        }
        return NSColor(srgbRed: sum.red / sum.weight, green: sum.green / sum.weight,
                       blue: sum.blue / sum.weight, alpha: 1)
    }
}
#endif
