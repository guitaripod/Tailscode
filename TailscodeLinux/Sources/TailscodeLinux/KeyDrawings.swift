import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A part of something drawn in one piece that a pointer presses by itself, in the drawing's own
/// coordinates.
struct KeyPiece {
    let frame: SplitRect
    let words: String

    init(x: Double, y: Double, width: Double, height: Double, words: String) {
        frame = SplitRect(x: x, y: y, width: width, height: height)
        self.words = words
    }

    init(_ rect: NeuralRect, words: String) {
        self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height, words: words)
    }
}

/// Drawings with parts that no widget stands for. Each is asked for its parts at the moment letters
/// are given out, and takes the press on one as it takes a click on that spot.
final class KeyDrawings: @unchecked Sendable {
    typealias Click = (_ x: Double, _ y: Double, _ button: Int) -> Void

    private struct Offer {
        let drawing: Gtk.WeakWidget
        let click: Click
        let pieces: () -> [KeyPiece]
    }

    private var offers: [UInt: Offer] = [:]

    func offer(
        _ drawing: UnsafeMutablePointer<GtkWidget>, click: @escaping Click, pieces: @escaping () -> [KeyPiece]
    ) {
        offers = offers.filter { $0.value.drawing.widget != nil }
        offers[UInt(bitPattern: drawing)] = Offer(drawing: Gtk.WeakWidget(drawing), click: click, pieces: pieces)
    }

    /// Whether this drawing has parts to press now.
    func hasPieces(_ drawing: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard let offer = offers[UInt(bitPattern: drawing)], offer.drawing.widget == drawing else { return false }
        return !offer.pieces().isEmpty
    }

    /// Every part of a drawing on this surface that shows and that a pointer would reach.
    func targets(on native: UnsafeMutablePointer<GtkWidget>) -> [KeyTarget] {
        offers.values.flatMap { offer -> [KeyTarget] in
            guard let drawing = offer.drawing.widget, let shown = KeyTarget.shown(drawing, on: native),
                let corner = KeyTarget.corner(of: drawing, on: native)
            else { return [] }
            return offer.pieces().compactMap { target(for: $0, of: offer, at: corner, within: shown, on: native) }
        }
    }

    private func target(
        for piece: KeyPiece, of offer: Offer, at corner: (x: Double, y: Double), within shown: SplitRect,
        on native: UnsafeMutablePointer<GtkWidget>
    ) -> KeyTarget? {
        let left = max(shown.x, corner.x + piece.frame.x)
        let top = max(shown.y, corner.y + piece.frame.y)
        let seen = SplitRect(
            x: left, y: top, width: min(shown.maxX, corner.x + piece.frame.maxX) - left,
            height: min(shown.maxY, corner.y + piece.frame.maxY) - top)
        guard seen.width >= Self.least, seen.height >= Self.least,
            gtk_widget_pick(native, seen.midX, seen.midY, GTK_PICK_DEFAULT) == offer.drawing.widget
        else { return nil }
        let click = offer.click
        let spot = (x: seen.midX - corner.x, y: seen.midY - corner.y)
        var target = KeyTarget(widget: offer.drawing, deed: TAILSCODE_KEY_CLICK, frame: seen, turn: .detail)
        target.called = piece.words
        target.run = { click(spot.x, spot.y, 1) }
        target.menu = { click(spot.x, spot.y, 3) }
        return target
    }

    /// The least of a part that has to show for letters on it to point at anything.
    private static let least = 6.0
}
