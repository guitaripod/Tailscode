import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// A figure's still motes painted once with cairo and drawn as one picture until they change: a
/// maker's traced mark is hundreds of motes that stay put while only a comet of them moves, and
/// building a node for each of those every frame cost the software renderer a third of its frame.
final class WatchStillMotes: @unchecked Sendable {
    private let picture = WallPicture()
    private var shown: [WallEmblemPiece] = []
    private var generation = 0
    private var rect = WatchRect(x: 0, y: 0, width: 0, height: 0)

    /// How many times the motes were painted, for a check that a moving frame paints nothing.
    var paints: Int { picture.paints }

    func draw(_ still: [WallEmblemPiece], in snapshot: WallSnapshot) {
        guard !still.isEmpty else { return }
        if still != shown {
            shown = still
            generation &+= 1
            rect = Self.bounds(of: still)
        }
        let rect = self.rect
        guard rect.width > 0, rect.height > 0 else { return }
        picture.ensure(String(generation), width: rect.width, height: rect.height, in: snapshot) { cr, _, _ in
            Self.paint(still, in: cr, from: rect)
        }
        snapshot.picture(picture, rect)
    }

    /// The whole pixels every mote and its halo cover, with a pixel to spare for the edge's softening.
    private static func bounds(of pieces: [WallEmblemPiece]) -> WatchRect {
        var low = (x: Double.infinity, y: Double.infinity)
        var high = (x: -Double.infinity, y: -Double.infinity)
        for piece in pieces {
            guard case .dot(let x, let y, let size, _) = piece.shape else { continue }
            let reach = size >= 7 ? size * 1.05 : size / 2
            low = (min(low.x, x - reach), min(low.y, y - reach))
            high = (max(high.x, x + reach), max(high.y, y + reach))
        }
        guard low.x <= high.x, low.y <= high.y else { return WatchRect(x: 0, y: 0, width: 0, height: 0) }
        let x = (low.x - 1).rounded(.down)
        let y = (low.y - 1).rounded(.down)
        return WatchRect(x: x, y: y, width: (high.x + 1).rounded(.up) - x, height: (high.y + 1).rounded(.up) - y)
    }

    /// Each mote as the wall's own disc node draws it: a faint halo for a large one, then its core.
    private static func paint(_ pieces: [WallEmblemPiece], in cr: OpaquePointer, from origin: WatchRect) {
        for piece in pieces {
            guard case .dot(let x, let y, let size, let alpha) = piece.shape else { continue }
            let ink = PartyInk(red: piece.ink.red, green: piece.ink.green, blue: piece.ink.blue)
            if size >= 7 { disc(cr, x - origin.x, y - origin.y, radius: size * 1.05, ink: ink, alpha: alpha * 0.14) }
            disc(cr, x - origin.x, y - origin.y, radius: size / 2, ink: ink, alpha: alpha)
        }
    }

    private static func disc(
        _ cr: OpaquePointer, _ x: Double, _ y: Double, radius: Double, ink: PartyInk, alpha: Double
    ) {
        guard radius > 0, alpha > 0.001 else { return }
        cairo_new_path(cr)
        cairo_arc(cr, x, y, radius, 0, 2 * .pi)
        ink.set(cr, alpha: min(1, alpha))
        cairo_fill(cr)
    }
}
