import Foundation

/// The ground the fighters stand on, cut from the fight area's shape: a floor across the bottom and
/// two ledges, side by side on a wide screen and stepped one above the other on a tall one. Each
/// roster slot has a home spot that never depends on how many others are in, so nobody's home moves
/// when someone joins or leaves.
struct ArenaGround: Sendable, Equatable {
    struct Ledge: Sendable, Equatable {
        var left: Double
        var right: Double
        var y: Double
        var thickness: Double

        var middle: Double { (left + right) / 2 }
    }

    let stage: ArenaStage
    let ledges: [Ledge]
    /// The side of the square a fighter's face is drawn in.
    let size: Double

    static let slots = AgentWall.maxTiles

    init(stage: ArenaStage) {
        self.stage = stage
        let w = stage.width, h = stage.height - stage.top, top = stage.top
        size = min(140, max(36, min(h * 0.14, w * 0.095)))
        let floor = Ledge(left: w * 0.04, right: w * 0.96, y: top + h * 0.86, thickness: max(10, h * 0.05))
        let thin = max(6, h * 0.022)
        if w >= h {
            ledges = [
                floor,
                Ledge(left: w * 0.1, right: w * 0.36, y: top + h * 0.5, thickness: thin),
                Ledge(left: w * 0.64, right: w * 0.9, y: top + h * 0.5, thickness: thin),
            ]
        } else {
            ledges = [
                floor,
                Ledge(left: w * 0.05, right: w * 0.47, y: top + h * 0.6, thickness: thin),
                Ledge(left: w * 0.53, right: w * 0.95, y: top + h * 0.34, thickness: thin),
            ]
        }
    }

    /// Where slot `slot` stands when nothing moves it: three across the floor, one on each ledge,
    /// and the sixth at the floor's far end.
    func home(_ slot: Int) -> ArenaPoint {
        let floor = ledges[0]
        let span = floor.right - floor.left
        switch slot % ArenaGround.slots {
        case 0: return ArenaPoint(x: floor.left + span * 0.3, y: floor.y)
        case 1: return ArenaPoint(x: floor.left + span * 0.7, y: floor.y)
        case 2: return ArenaPoint(x: floor.left + span * 0.5, y: floor.y)
        case 3: return ArenaPoint(x: ledges[1].middle, y: ledges[1].y)
        case 4: return ArenaPoint(x: ledges[2].middle, y: ledges[2].y)
        default: return ArenaPoint(x: floor.left + span * 0.9, y: floor.y)
        }
    }

    /// The ledge a point stands on: the one whose top is nearest below or at it.
    func ledge(at point: ArenaPoint) -> Int {
        var best = 0
        var gap = Double.infinity
        for (index, ledge) in ledges.enumerated()
        where point.x >= ledge.left - 1 && point.x <= ledge.right + 1 {
            let distance = abs(ledge.y - point.y)
            if distance < gap {
                gap = distance
                best = index
            }
        }
        return best
    }

    /// A spot on the same ledge as `point`, within `reach` of `around`, kept off the ledge's ends.
    func spot(on index: Int, around x: Double, reach: Double, unit: Double) -> ArenaPoint {
        let ledge = ledges[min(index, ledges.count - 1)]
        let inset = min(size * 0.5, (ledge.right - ledge.left) * 0.25)
        let lo = ledge.left + inset, hi = ledge.right - inset
        let wanted = x + (unit * 2 - 1) * reach
        return ArenaPoint(x: min(hi, max(lo, wanted)), y: ledge.y)
    }

    /// The spot beside `target` a fighter coming from `from` lands on to hit it, on the target's
    /// own ledge and never off its end.
    func flank(_ target: ArenaPoint, from: ArenaPoint) -> ArenaPoint {
        let index = ledge(at: target)
        let ledge = ledges[index]
        let side: Double = from.x <= target.x ? -1 : 1
        var x = target.x + side * size * 1.1
        if x < ledge.left + size * 0.3 || x > ledge.right - size * 0.3 { x = target.x - side * size * 1.1 }
        return ArenaPoint(x: min(ledge.right - size * 0.3, max(ledge.left + size * 0.3, x)), y: ledge.y)
    }

    /// The ground drawn: each ledge as a slab with a lit top edge.
    func paints(_ palette: WallPalette) -> [ArenaPaint] {
        var out: [ArenaPaint] = []
        for (index, ledge) in ledges.enumerated() {
            let lip = ledge.thickness * (index == 0 ? 0.6 : 0.4)
            let slab = [
                ArenaPoint(x: ledge.left, y: ledge.y),
                ArenaPoint(x: ledge.right, y: ledge.y),
                ArenaPoint(x: ledge.right - lip, y: ledge.y + ledge.thickness),
                ArenaPoint(x: ledge.left + lip, y: ledge.y + ledge.thickness),
            ]
            out.append(ArenaPaint(shape: .fill(slab), ink: palette.deep.mixed(with: palette.rule, 0.35), alpha: 0.95))
            let edge = [ArenaPoint(x: ledge.left, y: ledge.y), ArenaPoint(x: ledge.right, y: ledge.y)]
            let lit = palette.text.mixed(with: palette.working, 0.45)
            out.append(ArenaPaint(shape: .stroke(edge, width: size * 0.12), ink: lit, alpha: 0.1))
            out.append(ArenaPaint(shape: .stroke(edge, width: max(2, size * 0.022)), ink: lit, alpha: 0.85))
        }
        return out
    }
}
