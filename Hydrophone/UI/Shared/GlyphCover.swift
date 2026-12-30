import SwiftUI

/// Stand-in for a missing cover: the title's first letters on a dotted tile.
struct GlyphCover: View {
    let title: String
    let size: CGFloat
    /// Center the letters, where a circle would cut them off in the corner.
    var isRound = false

    var body: some View {
        let tone = Self.tone(for: title)
        Canvas { context, canvas in
            context.fill(Path(CGRect(origin: .zero, size: canvas)), with: .color(tone.fill))
            // The dots only read as a texture from about thumbnail size up.
            guard size >= 80 else { return }
            let step = size / 14
            for x in stride(from: step / 2, to: canvas.width, by: step) {
                for y in stride(from: step / 2, to: canvas.height, by: step) {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.5, height: 1.5)),
                                 with: .color(tone.letters.opacity(0.45)))
                }
            }
        }
        .overlay(alignment: isRound ? .center : .bottomLeading) {
            Text(Self.letters(of: title))
                .font(.geistMono(size * (isRound ? 0.42 : 0.62))).kerning(-size * 0.04)
                .foregroundStyle(tone.letters)
                .fixedSize()
                .padding(.leading, isRound ? 0 : size * 0.05)
                .offset(y: isRound ? 0 : size * 0.12)
        }
        .frame(width: size, height: size)
        .clipped()
        .accessibilityHidden(true)
    }

    /// Up to two letters of the first word that isn't an article.
    nonisolated static func letters(of title: String) -> String {
        let words = title.split { !$0.isLetter && !$0.isNumber }
        let articles: Set<String> = ["the", "a", "an"]
        let word = words.first { !articles.contains($0.lowercased()) } ?? words.first
        return word.map { $0.prefix(1).uppercased() + $0.dropFirst().prefix(1).lowercased() } ?? "?"
    }

    /// Stable per title. (`hashValue` differs between launches.)
    private static func tone(for title: String) -> (fill: Color, letters: Color) {
        let tones: [(Color, Color)] = [(.selected, .ink), (.ink, .inkInverse), (.hiRes, .inkInverse)]
        return tones[title.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 997 } % tones.count]
    }
}
