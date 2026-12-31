import SwiftUI

extension View {
    /// Shows what `Notices` has to say, over this view.
    func showsNotices(at edge: VerticalEdge = .bottom, inset: CGFloat) -> some View {
        modifier(NoticeOverlay(edge: edge, inset: inset))
    }
}

private struct NoticeOverlay: ViewModifier {
    let edge: VerticalEdge
    let inset: CGFloat
    @Environment(LibraryModel.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let notice = library.notices.current
        content
            .overlay(alignment: edge == .top ? .top : .bottom) {
                ZStack {
                    if let notice {
                        NoticeView(notice: notice)
                            .id(notice.id)
                            .transition(reduceMotion ? .opacity
                                : .opacity.combined(with: .offset(y: edge == .top ? -8 : 8)))
                    }
                }
                .animation(.easeOut(duration: 0.2), value: notice)
                .padding(edge == .top ? .top : .bottom, inset)
                .padding(.horizontal, 16)
                .allowsHitTesting(false)
            }
            .onChange(of: notice) {
                if let notice { AccessibilityNotification.Announcement(notice.text).post() }
            }
    }
}

private struct NoticeView: View {
    let notice: Notices.Notice
    #if os(macOS)
    private static let fontSize = 13.0
    #else
    private static let fontSize = 15.0
    #endif

    var body: some View {
        HStack(spacing: 8) {
            if notice.isFailure {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: Self.fontSize - 1, weight: .medium)).foregroundStyle(.danger)
            }
            Text(notice.text)
                .font(.geist(Self.fontSize)).foregroundStyle(.ink)
                .lineLimit(notice.isFailure ? 4 : 1)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(.raised, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.hairline) }
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .frame(maxWidth: 440)
        .accessibilityHidden(true)   // read out when it appears
    }
}
