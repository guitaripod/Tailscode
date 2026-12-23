import Foundation

/// How every joint of a figure is turned, moved and sized away from how it was carved.
struct RaidPose: Sendable, Equatable {
    var turns: [RaidTurn]
    var moves: [RaidPlace]
    var sizes: [RaidPlace]

    init(joints: Int) {
        turns = Array(repeating: .none, count: joints)
        moves = Array(repeating: RaidPlace(), count: joints)
        sizes = Array(repeating: RaidPlace(1, 1, 1), count: joints)
    }

    static func mix(_ a: RaidPose, _ b: RaidPose, _ k: Float) -> RaidPose {
        guard k > 0.001 else { return a }
        guard k < 0.999 else { return b }
        var out = a
        for index in out.turns.indices {
            out.turns[index] = .mix(a.turns[index], b.turns[index], k)
            out.moves[index] = .mix(a.moves[index], b.moves[index], k)
            out.sizes[index] = .mix(a.sizes[index], b.sizes[index], k)
        }
        return out
    }
}

/// A figure's joints with the names its moves are told by, and what turns a pose into the rows a renderer
/// bends its skin with.
struct RaidRig: Sendable {
    let figure: RaidFigure
    private let index: [String: Int]
    private let offsets: [RaidPlace]
    /// Which joint each bone is, by the bone's own number.
    private let bones: [Int?]
    /// The joints of a leg, from the hip down; nil for a figure that has none on that side.
    let left: Leg?
    let right: Leg?

    struct Leg: Sendable {
        var thigh: Int
        var shin: Int
        var foot: Int
    }

    init(_ figure: RaidFigure) {
        self.figure = figure
        index = Dictionary(figure.joints.enumerated().map { ($1.name, $0) }, uniquingKeysWith: { first, _ in first })
        offsets = figure.joints.map { joint in joint.parent < 0 ? joint.place : joint.place - figure.joints[joint.parent].place }
        let bones = RaidBone.names.map { [index] in index[$0] }
        func leg(_ thigh: RaidBone, _ shin: RaidBone, _ foot: RaidBone) -> Leg? {
            guard let thigh = bones[thigh.rawValue], let shin = bones[shin.rawValue], let foot = bones[foot.rawValue] else { return nil }
            return Leg(thigh: thigh, shin: shin, foot: foot)
        }
        self.bones = bones
        left = leg(.thighL, .shinL, .footL)
        right = leg(.thighR, .shinR, .footR)
    }

    subscript(name: String) -> Int? { index[name] }
    subscript(bone: RaidBone) -> Int? { bones[bone.rawValue] }

    /// Where every joint is, one after another, with the figure standing in `stand`.
    func frames(_ pose: RaidPose, in stand: RaidFrame) -> [RaidFrame] {
        var out: [RaidFrame] = []
        out.reserveCapacity(figure.joints.count)
        for (n, joint) in figure.joints.enumerated() {
            let own = RaidFrame(pose.turns[n], scale: pose.sizes[n], at: offsets[n] + pose.moves[n])
            out.append((joint.parent < 0 ? stand : out[joint.parent]) * own)
        }
        return out
    }

    /// The rows for a renderer: three to a joint, taking a corner's numbers straight to the arena.
    func skin(_ frames: [RaidFrame], into rows: inout [SIMD4<Float>]) {
        for (n, frame) in frames.enumerated() {
            let rest = SIMD4(figure.joints[n].place, 0)
            func row(_ r: SIMD4<Float>) -> SIMD4<Float> {
                let off = r.w - (r * rest).sum()
                return SIMD4(r.x * figure.extent, r.y * figure.extent, r.z * figure.extent, off)
            }
            rows.append(row(frame.x))
            rows.append(row(frame.y))
            rows.append(row(frame.z))
        }
    }

    /// Where a spot of the skin that hangs on a joint is, given where it was carved.
    func point(_ name: String, _ off: RaidPlace = RaidPlace(), _ frames: [RaidFrame]) -> RaidPlace? {
        index[name].map { frames[$0].apply(off) }
    }
}
