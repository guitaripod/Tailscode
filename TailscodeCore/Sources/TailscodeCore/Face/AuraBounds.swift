import Foundation

/// The room a face's aura burns in, in the hero's 24-unit box: how far up and to either side a
/// flame may reach before it meets the edge of what it is painted on, the card it stands on or the
/// words beside it. A flame that would pass it bends short of it instead, so a tongue always ends
/// in its own tip and never in a straight cut, and a taller blaze still stands taller.
public struct AuraBounds: Sendable, Equatable {
    public var top: Double
    public var left: Double
    public var right: Double

    /// The room round a face whose square is `side` across with its character on `heroShare` of
    /// it, when the aura may burn `above`, `left` and `right` past that square, in the client's
    /// own lengths.
    public init(side: Double, heroShare: Double, above: Double, left: Double, right: Double) {
        let unit = max(1e-6, side * heroShare / 24)
        top = 12 - (side / 2 + above) / unit
        self.left = 12 - (side / 2 + left) / unit
        self.right = 12 + (side / 2 + right) / unit
    }

    /// Over how many units before an edge a flame begins to bend, above the head and at the sides.
    static let headway = 6.0, sideway = 4.0

    /// `past` units beyond where bending begins, brought inside `depth`: one for one at first, and
    /// never all the way.
    private static func bend(_ past: Double, within depth: Double) -> Double {
        past > 0 ? depth * (1 - exp(-past / depth)) : past
    }

    func bring(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        let knee = (top: top + AuraBounds.headway, left: left + AuraBounds.sideway, right: right - AuraBounds.sideway)
        var at = (x: x, y: y)
        if y < knee.top { at.y = knee.top - AuraBounds.bend(knee.top - y, within: AuraBounds.headway) }
        if x > knee.right { at.x = knee.right + AuraBounds.bend(x - knee.right, within: AuraBounds.sideway) }
        if x < knee.left { at.x = knee.left - AuraBounds.bend(knee.left - x, within: AuraBounds.sideway) }
        return at
    }
}

extension FaceAura {
    /// The same aura with every flame, bolt and mote brought inside `room`. Its glow stays as it
    /// is: light has no edge to cut.
    func inside(_ room: AuraBounds) -> FaceAura {
        var fitted = self
        fitted.behind = behind.map { $0.inside(room) }
        fitted.front = front.map { $0.inside(room) }
        return fitted
    }
}

extension FaceLight {
    fileprivate func inside(_ room: AuraBounds) -> FaceLight {
        var light = self
        light.outline = BrandOutline(
            steps: outline.steps.map { step in
                switch step {
                case .move(let x, let y):
                    let at = room.bring(x, y)
                    return .move(x: at.x, y: at.y)
                case .line(let x, let y):
                    let at = room.bring(x, y)
                    return .line(x: at.x, y: at.y)
                case .curve(let x1, let y1, let x2, let y2, let x, let y):
                    let first = room.bring(x1, y1), second = room.bring(x2, y2), at = room.bring(x, y)
                    return .curve(x1: first.x, y1: first.y, x2: second.x, y2: second.y, x: at.x, y: at.y)
                case .close: return .close
                }
            })
        return light
    }
}
