import SwiftUI

/// A thin slider for the scrubber and the volume; on the Mac its thumb appears
/// on hover.
/// Dragging updates `value`; `onEditingChanged(false)`
/// fires on release so the scrubber can seek once rather than continuously.
struct SlimSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var fill: Color = .ink
    /// Fill while hovered or dragged.
    var activeFill: Color = .ink
    /// Spoken value for assistive tech (e.g. "1:23 of 4:05"); defaults to a
    /// percentage of the range.
    var accessibilityValueText: String?
    var onEditingChanged: (Bool) -> Void = { _ in }

    @State private var editing = false
    @State private var hovering = false

    #if os(macOS)
    private let trackHeight = 4.0
    private let thumbSize = 12.0
    private let height = 16.0
    private let hidesThumb = true
    #else
    private let trackHeight = 6.0
    private let thumbSize = 14.0
    private let height = 32.0
    private let hidesThumb = false
    #endif
    private var active: Bool { editing || hovering }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let thumbRadius = thumbSize / 2
            let usable = max(width - thumbSize, 0.0001)
            let span = max(range.upperBound - range.lowerBound, .leastNonzeroMagnitude)
            let fraction = min(max((value - range.lowerBound) / span, 0), 1)
            let thumbX = thumbRadius + fraction * usable

            ZStack(alignment: .leading) {
                Capsule().fill(.well)
                    .frame(height: trackHeight)
                Capsule().fill(active ? activeFill : fill)
                    .frame(width: fraction * width, height: trackHeight)
                Circle().fill(.ink)
                    .frame(width: thumbSize, height: thumbSize)
                    .opacity(active || !hidesThumb ? 1 : 0)
                    .offset(x: thumbX - thumbRadius)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !editing { editing = true; onEditingChanged(true) }
                        let dragFraction = min(max((drag.location.x - thumbRadius) / usable, 0), 1)
                        value = range.lowerBound + dragFraction * span
                    }
                    .onEnded { _ in
                        editing = false
                        onEditingChanged(false)
                    }
            )
            // Custom gesture-driven control → expose slider semantics by hand:
            // a value plus increment/decrement (also drives Full Keyboard Access).
            .accessibilityElement()
            .accessibilityValue(accessibilityValueText ?? "\(Int((fraction * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                let step = span / 20
                onEditingChanged(true)
                switch direction {
                case .increment: value = min(range.upperBound, value + step)
                case .decrement: value = max(range.lowerBound, value - step)
                @unknown default: break
                }
                onEditingChanged(false)
            }
        }
        // Taller than the visible track, so it's easy to grab.
        .frame(height: height)
    }
}
