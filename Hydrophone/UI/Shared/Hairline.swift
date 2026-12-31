import SwiftUI

/// A thin line between parts of a page or panel.
struct Hairline: View {
    var body: some View { Rectangle().fill(.hairline).frame(height: 1) }
}
