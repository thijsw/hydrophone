import SwiftUI

/// A bare symbol with room around it for a finger. The room is part of the
/// button: a frame around a button doesn't take taps.
struct SymbolButtonStyle: ButtonStyle {
    var size: CGFloat = 18
    var room = CGSize(width: 44, height: 44)
    /// Where the symbol sits in its room.
    var alignment = Alignment.center

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: size))
            .frame(width: room.width, height: room.height, alignment: alignment)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
