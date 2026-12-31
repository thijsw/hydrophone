import SwiftUI

/// Async, cached cover-art view with a placeholder. Requests a server-resized
/// image at roughly the displayed point size × screen scale.
struct ArtworkView: View {
    let coverArt: String?
    /// Cache identity — pass `song.artworkKey`/`album.artworkKey` so all
    /// surfaces showing one album's art share entries (defaults to the id).
    var cacheKey: String?
    var size: CGFloat
    var cornerRadius: CGFloat = 6
    /// SF Symbol shown while there is no artwork (branding surfaces pass the
    /// app icon's waveform).
    var placeholderSymbol: String = "music.note"
    /// With a title, a missing cover becomes a `GlyphCover` instead.
    var title: String?

    @State private var image: PlatformImage?
    /// The lookup finished without a cover (as opposed to still loading).
    @State private var isMissing = false
    /// It took a while, so it fades in instead of popping up.
    @State private var isLate = false

    init(coverArt: String?, cacheKey: String? = nil, size: CGFloat, cornerRadius: CGFloat = 6,
         placeholderSymbol: String = "music.note", title: String? = nil) {
        self.coverArt = coverArt
        self.cacheKey = cacheKey
        self.size = size
        self.cornerRadius = cornerRadius
        self.placeholderSymbol = placeholderSymbol
        self.title = title
        // Seed from any already-cached variant so cached art shows immediately
        // (no placeholder flash when the same art is shown at a different size).
        _image = State(initialValue: ArtworkCache.shared.cachedVariant(key: cacheKey ?? coverArt))
    }

    /// The cover of a song's album; without a song, the placeholder.
    init(song: Song?, size: CGFloat, cornerRadius: CGFloat = 6, placeholderSymbol: String = "music.note") {
        self.init(coverArt: song?.coverArt, cacheKey: song?.artworkKey, size: size, cornerRadius: cornerRadius,
                  placeholderSymbol: placeholderSymbol, title: song.map { $0.album ?? $0.title })
    }

    init(album: Album, size: CGFloat, cornerRadius: CGFloat = 6) {
        self.init(coverArt: album.coverArt, cacheKey: album.artworkKey, size: size, cornerRadius: cornerRadius,
                  title: album.name)
    }

    /// Requested pixel size: displayed points × screen scale, rounded up to a
    /// 160px quantum so live resizes (the geometry-sized hero) reuse a handful
    /// of cache entries instead of fetching one variant per pixel.
    private var fetchPixels: Int {
        #if os(macOS)
        let scale = 2.0
        #else
        let scale = 3.0
        #endif
        return max(Int((size * scale / 160).rounded(.up)) * 160, 160)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(platform: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else if let title {
                if isMissing {
                    GlyphCover(title: title, size: size, isRound: cornerRadius * 2 >= size)
                } else {
                    Rectangle().fill(.hover)
                }
            } else {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.quaternary)
                    .overlay {
                        // Scaled with the view so the glyph reads at hero
                        // sizes too (fixed imageScale vanished at 200pt+).
                        Image(systemName: placeholderSymbol)
                            .font(.system(size: max(12, size * 0.22)))
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .animation(isLate ? .easeOut(duration: 0.2) : nil, value: image != nil)
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        // Keyed on the fetch size as well as the id: views measured by
        // GeometryReader (the Now Playing hero) first render at a placeholder
        // size, and the fetch must re-run once the real width is known.
        .task(id: "\(cacheKey ?? coverArt ?? "")-\(fetchPixels)") {
            // Show a cached variant for this identity at once (nil here clears
            // stale art when the identity changes), then upgrade to the
            // fetched size (keep the variant if the fetch fails).
            isLate = false
            image = ArtworkCache.shared.cachedVariant(key: cacheKey ?? coverArt)
            let start = ContinuousClock.now
            if let exact = await ArtworkCache.shared.image(coverArt: coverArt, cacheKey: cacheKey,
                                                           size: fetchPixels) {
                isLate = start.duration(to: .now) > .milliseconds(100)
                image = exact
            }
            isMissing = image == nil
        }
    }
}
