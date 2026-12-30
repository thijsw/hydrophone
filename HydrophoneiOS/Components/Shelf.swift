import SwiftUI

/// A titled row of tiles that scrolls sideways.
struct Shelf<Accessory: View, Content: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title)
                Spacer()
                accessory
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) { content }
            }
            .scrollClipDisabled()
        }
    }
}

extension Shelf where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}

extension View {
    /// The room beside a page's content.
    func pageMargins() -> some View { padding(.horizontal, 16) }
}
