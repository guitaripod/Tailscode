import Foundation

/// How a sculpted character stands at one instant: where every run of its flat drawing is moved to, what bends
/// all of it, and what its eyes do. The rig that poses the flat drawing answers it with every frame, so the
/// sculpture moves exactly as the drawing does.
public struct SculptPose: Sendable, Equatable {
    public let mark: BrandMark
    /// Where each run is moved to before the whole of it is bent and stood, its holder's way with its own.
    var runs: [FaceAffine]
    var bend: MarkRig.Bend?
    var body: FaceAffine
    /// Where what each eye turned into stands, its own size and place in it, or none while they are eyes: an
    /// arch when it is glad, a cross on a failure, and its lid when it is shut.
    var moods: [FaceAffine] = []
    /// Which of those it is.
    var mood = CastSculpt.Kind.glad
    /// How far the character looks aside and down, in units: what stands toward the eye goes that way with its
    /// eyes, which is what turns its head.
    var turn = SIMD2<Float>()
    /// The light in one that has any (`MarkCharacter.light`).
    var glow = SculptGlow.rest

    /// How far the nearest point of a character goes with its eyes, as a share of how far they go.
    private static let turns: Float = 0.62

    /// The character as it was sculpted, for an icon.
    public static func rest(_ mark: BrandMark) -> SculptPose { rest(mark, glow: .shown) }

    /// The same for a face that holds still, with the light its level and its pose give it.
    static func rest(_ mark: BrandMark, glow: SculptGlow) -> SculptPose {
        SculptPose(mark: mark, runs: Array(repeating: .identity, count: MarkAnatomy.of(mark).parts.count), bend: nil, body: .identity, glow: glow)
    }

    /// A corner where it is laid, and what of the page is pinned there.
    struct Point: Sendable {
        var x: Float, y: Float
        var u: Float, v: Float
        /// How strongly what is pinned there burns, for a layer of light.
        var light: Float = 0
    }

    /// The character's net as it stands, its layers one over another.
    func net(of sculpt: CastSculpt) -> SculptNet {
        var net = SculptNet()
        lay(sculpt, into: &net)
        return net
    }

    /// The same laid in a net that is kept from one instant to the next, in place of what was in it.
    func lay(_ sculpt: CastSculpt, into net: inout SculptNet) {
        net.points.removeAll(keepingCapacity: true)
        net.cells.removeAll(keepingCapacity: true)
        net.stretches.removeAll(keepingCapacity: true)
        net.points.reserveCapacity(sculpt.corners.count + 8)
        net.cells.reserveCapacity(sculpt.cells.count + 2)
        let heart = MarkCharacter.of(mark).light?.heart
        for layer in sculpt.layers {
            switch layer.kind {
            case .left, .right, .body, .vein:
                guard layer.kind == .body || layer.kind == .vein || moods.isEmpty, runs.indices.contains(layer.run) else { continue }
                lay(layer, of: sculpt, by: runs[layer.run], heart: heart, into: &net)
            case .glad, .crossed, .shut:
                guard mood == layer.kind else { continue }
                for map in moods { lay(layer, of: sculpt, by: map, heart: heart, into: &net) }
            }
        }
    }

    private func lay(_ layer: CastSculpt.Layer, of sculpt: CastSculpt, by map: FaceAffine, heart: SIMD2<Float>?, into net: inout SculptNet) {
        let base = net.points.count - layer.corners.lowerBound, shines = layer.kind == .vein
        net.extend(by: layer.cells.count, shines: shines)
        let turned = turn * Self.turns, whole = bend == nil ? map.then(body) : map
        for corner in sculpt.corners[layer.corners] {
            var at = whole.apply(Double(corner.x + turned.x * corner.z), Double(corner.y + turned.y * corner.z))
            if let bend {
                let bent = bend.apply(at.x, at.y)
                at = body.apply(bent.0, bent.1)
            }
            net.points.append(Point(x: Float(at.x), y: Float(at.y), u: corner.u, v: corner.v, light: shines ? glow.strength(at: corner.x, corner.y, from: heart) : 0))
        }
        for cell in sculpt.cells[layer.cells] {
            net.cells.append((UInt16(Int(cell.0) + base), UInt16(Int(cell.1) + base), UInt16(Int(cell.2) + base), UInt16(Int(cell.3) + base)))
        }
    }

    /// Whether its head is turned no further from the way it is in `other` than `units`, and the light in it is the same.
    func turnsLike(_ other: SculptPose, within units: Double) -> Bool {
        mark == other.mark && abs(turn.x - other.turn.x) < Float(units) && abs(turn.y - other.turn.y) < Float(units)
            && (glow == other.glow || MarkCharacter.of(mark).light == nil || glow.looksLike(other.glow))
    }
}

/// A character's corners as they are laid, in the 24-unit box, and the cells between them back to front.
struct SculptNet: Sendable {
    var points: [SculptPose.Point] = []
    var cells: [(UInt16, UInt16, UInt16, UInt16)] = []
    /// The cells again in the order they are laid, each stretch of them either what the character is made of or the
    /// light in it.
    var stretches: [(cells: Range<Int>, shines: Bool)] = []

    fileprivate mutating func extend(by count: Int, shines: Bool) {
        if let last = stretches.last, last.shines == shines {
            stretches[stretches.count - 1].cells = last.cells.lowerBound..<last.cells.upperBound + count
        } else {
            stretches.append((cells.count..<cells.count + count, shines))
        }
    }
}
