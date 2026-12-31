import SwiftUI

/// What the songs of an album or playlist have in common: "FLAC", "24/96".
struct QualityBadges: View {
    let tracks: [Song]

    var body: some View {
        HStack(spacing: 6) {
            if let format = shared(\.qualityLabel) { Badge(text: format) }
            if let resolution = shared(\.resolutionLabel) {
                Badge(text: resolution, isHiRes: tracks.contains(where: \.isHiRes))
            }
        }
    }

    /// A label all tracks have in common (nil for a mix).
    private func shared(_ label: (Song) -> String?) -> String? {
        let labels = Set(tracks.map(label))
        return labels.count == 1 ? labels.first ?? nil : nil
    }
}
