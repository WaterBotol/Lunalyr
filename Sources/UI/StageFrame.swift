import SwiftUI

/// `frame(width:height:alignment: .topLeading)` for a stage that is drawn
/// again in every frame, and nothing asked of what is on it: a frame wants to
/// know the size of its content and where its edges are, and has every view
/// in it looked through for that, down to the last word.
struct StageFrame: ViewModifier {
    let width: CGFloat, height: CGFloat

    func body(content: Content) -> some View {
        Fixed(size: CGSize(width: width, height: height)) { content }
    }

    private struct Fixed: Layout {
        let size: CGSize
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { size }
        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for view in subviews { view.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(size)) }
        }
        func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
        func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
    }
}
