import SwiftUI

/// Stands each piece of a row where `places` says for the row's width, without asking any of them
/// how big it would like to be.
///
/// WidgetKit lays every presentation of a card out from nothing for each state it archives, with
/// every write and every push, and SwiftUI's stacks ask each child its size several times at every
/// level they are nested: six tiles built of stacks took a quarter of a second of the phone's
/// fastest core each time a turn moved on. A row's height and columns are known, so here they are
/// said instead of found, and each text is measured once, for the place it is given.
struct PlacedLayout: Layout {
    struct Place {
        var frame: CGRect
        var anchor: UnitPoint = .leading
    }

    let height: CGFloat
    let places: @Sendable (CGFloat) -> [Place]

    /// The width taken where the system asks with none or an endless one in mind.
    private static let usual: CGFloat = 320

    /// `bounds` with every measure the system left without an end given one: a surface may offer a card
    /// endless room, and a view placed at the middle or the far side of it ends the widget's process.
    private static func finite(_ bounds: CGRect) -> CGRect {
        CGRect(
            x: bounds.minX.isFinite ? bounds.minX : 0, y: bounds.minY.isFinite ? bounds.minY : 0,
            width: bounds.width.isFinite ? bounds.width : usual, height: bounds.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? Self.usual
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let bounds = Self.finite(bounds)
        for (subview, place) in zip(subviews, places(bounds.width)) {
            let frame = place.frame.offsetBy(dx: bounds.minX, dy: bounds.minY)
            subview.place(
                at: CGPoint(x: frame.minX + frame.width * place.anchor.x, y: frame.minY + frame.height * place.anchor.y),
                anchor: place.anchor, proposal: ProposedViewSize(frame.size))
        }
    }

    func explicitAlignment(
        of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? { nil }

    func explicitAlignment(
        of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? { nil }
}
