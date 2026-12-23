import Foundation

/// Every joint a boss may have, by the name its figure keeps it under. A move is told in these, and a
/// figure without one of them simply does not do that part of it.
enum RaidBone: Int, CaseIterable, Sendable {
    case root, hips, spine, chest, neck, head
    case shoulderL, armL, foreL, handL, shoulderR, armR, foreR, handR
    case thighL, shinL, footL, thighR, shinR, footR
    case wingL, tipL, wingR, tipR
    case skirtL, skirtR, skirtF, skirtB
    case coil1, coil2, coil3, coil4, coil5, coil6
    case tail1, tail2, tail3, tail4
    case neckB, headB

    static let all = allCases
    static let count = all.count
    static let names: [String] = all.map { "\($0)" }

    /// The same joint on the other side.
    var mirrored: RaidBone { Self.others[rawValue] }

    private static let others: [RaidBone] = all.map { bone in
        let name = names[bone.rawValue]
        guard let last = name.last, last == "L" || last == "R" else { return bone }
        let other = String(name.dropLast()) + (last == "L" ? "R" : "L")
        return names.firstIndex(of: other).flatMap(RaidBone.init(rawValue:)) ?? bone
    }

    /// How far down its limb it is, which is how late it follows: a shoulder leads and a hand comes after.
    var lag: Int {
        switch self {
        case .root, .hips, .spine, .chest: return 0
        case .neck, .head, .neckB, .headB, .shoulderL, .shoulderR, .armL, .armR, .coil1, .coil2, .coil3: return 1
        case .foreL, .foreR, .wingL, .wingR, .coil4, .coil5: return 2
        default: return 3
        }
    }
}

/// One held shape of a body: how far each joint is bent from how it was carved, in degrees, and how far the
/// whole of it is moved, in shares of its height.
struct RaidShape: Sendable {
    var bends: [(bone: RaidBone, x: Float, y: Float, z: Float)]
    /// The hips up, and all of it toward the army.
    var up: Float = 0
    var ahead: Float = 0
    /// How far one foot is off the ground: the right one, or the left where the move is mirrored.
    var foot: Float = 0

    init(_ bends: [(RaidBone, Float, Float, Float)], up: Float = 0, ahead: Float = 0, foot: Float = 0) {
        self.bends = bends.map { (bone: $0.0, x: $0.1, y: $0.2, z: $0.3) }
        self.up = up
        self.ahead = ahead
        self.foot = foot
    }
}

/// A body being bent: everything that wants a joint turned adds to it, and it comes out as one pose.
struct RaidBend: Sendable {
    var bends = [SIMD3<Float>](repeating: SIMD3(), count: RaidBone.count)
    var sizes = [SIMD3<Float>](repeating: SIMD3(1, 1, 1), count: RaidBone.count)
    var up: Float = 0
    var ahead: Float = 0
    /// How far each foot is off the ground, left and right.
    var feet = SIMD2<Float>(0, 0)

    mutating func add(_ bone: RaidBone, _ x: Float, _ y: Float = 0, _ z: Float = 0) { bends[bone.rawValue] += SIMD3(x, y, z) }

    /// The same on both sides, the right one the other way round.
    mutating func both(_ left: RaidBone, _ x: Float, _ y: Float = 0, _ z: Float = 0) {
        add(left, x, y, z)
        add(left.mirrored, x, -y, -z)
    }

    /// Part of a shape; `shares` is how much of it for each step down a limb.
    mutating func add(_ shape: RaidShape, _ shares: SIMD4<Float>, mirrored: Bool = false) {
        for bend in shape.bends {
            let bone = mirrored ? bend.bone.mirrored : bend.bone, side: Float = mirrored ? -1 : 1
            bends[bone.rawValue] += SIMD3(bend.x, bend.y * side, bend.z * side) * shares[bone.lag]
        }
        up += shape.up * shares[0]
        ahead += shape.ahead * shares[0]
        if mirrored { feet.x += shape.foot * shares[0] } else { feet.y += shape.foot * shares[0] }
    }

    /// Lets go of everything added so far by a share of it.
    mutating func ease(to share: Float) {
        for index in bends.indices { bends[index] *= share }
        up *= share
        ahead *= share
        feet *= share
    }
}

extension RaidShape {
    static func drawn(_ form: RaidForm) -> RaidShape {
        switch form {
        case .slam:
            return RaidShape(
                [
                    (.hips, -5, 0, 0), (.spine, -12, 0, 0), (.chest, -16, 0, 0), (.neck, 2, 0, 0), (.head, 12, 0, 0), (.shoulderL, 0, 0, 14), (.shoulderR, 0, 0, -14),
                    (.armL, -142, 0, 16), (.armR, -142, 0, -16), (.foreL, -46, 0, 0), (.foreR, -46, 0, 0), (.handL, -14, 0, 0), (.handR, -14, 0, 0),
                    (.wingL, 0, -22, 14), (.wingR, 0, 22, -14), (.tipL, 0, 0, 12), (.tipR, 0, 0, -12),
                ], up: 0.012, ahead: -0.03)
        case .sweep:
            return RaidShape(
                [
                    (.hips, 0, -14, 0), (.spine, -4, -22, 0), (.chest, -6, -30, 0), (.neck, 0, 24, 0), (.head, 4, 26, 0), (.shoulderR, 0, -14, -8),
                    (.armR, -46, 0, -66), (.foreR, -34, 0, 0), (.handR, -16, 0, 0), (.armL, -34, 0, 10), (.foreL, -58, 0, 0), (.wingL, 0, -10, 8), (.wingR, 0, 26, -18),
                ], up: -0.03, ahead: -0.02)
        case .stomp:
            return RaidShape(
                [
                    (.hips, -4, 0, 6), (.spine, -8, 0, 4), (.chest, -8, 0, 2), (.head, 14, 0, 0), (.armL, -24, 0, 44), (.armR, -24, 0, -44), (.foreL, -46, 0, 0), (.foreR, -46, 0, 0),
                    (.footR, 24, 0, 0), (.wingL, 0, -16, 18), (.wingR, 0, 16, -18),
                ], up: 0.02, ahead: 0, foot: 0.20)
        case .call:
            return RaidShape(
                [
                    (.spine, 10, 0, 0), (.chest, 14, 0, 0), (.neck, 8, 0, 0), (.head, 10, 0, 0), (.armL, -30, 0, 8), (.armR, -30, 0, -8), (.foreL, -88, 0, 0), (.foreR, -88, 0, 0),
                    (.handL, -20, 0, 0), (.handR, -20, 0, 0), (.wingL, 0, 20, -10), (.wingR, 0, -20, 10),
                ], up: -0.03)
        case .point:
            return RaidShape(
                [
                    (.spine, -4, -14, 0), (.chest, -6, -22, 0), (.neck, 0, 16, 0), (.head, 4, 16, 0), (.shoulderR, 0, -10, 0), (.armR, -52, 0, -28), (.foreR, -98, 0, 0),
                    (.handR, 18, 0, 0), (.armL, -14, 0, 14), (.foreL, -28, 0, 0),
                ], ahead: -0.02)
        case .breath:
            return RaidShape(
                [
                    (.hips, -3, 0, 0), (.spine, -14, 0, 0), (.chest, -20, 0, 0), (.neck, -14, 0, 0), (.head, -14, 0, 0), (.armL, 14, 0, 30), (.armR, 14, 0, -30), (.foreL, -40, 0, 0),
                    (.foreR, -40, 0, 0), (.wingL, 0, -24, 16), (.wingR, 0, 24, -16), (.neckB, -14, 0, 0), (.headB, -14, 0, 0),
                ], up: 0.01, ahead: -0.04)
        case .roar:
            return RaidShape(
                [
                    (.hips, 6, 0, 0), (.spine, 16, 0, 0), (.chest, 20, 0, 0), (.neck, 12, 0, 0), (.head, 12, 0, 0), (.armL, -44, 0, 0), (.armR, -44, 0, 0), (.foreL, -92, 0, 0),
                    (.foreR, -92, 0, 0), (.wingL, 0, 34, -20), (.wingR, 0, -34, 20), (.tipL, 0, 24, 0), (.tipR, 0, -24, 0), (.neckB, 12, 0, 0), (.headB, 12, 0, 0),
                ], up: -0.07)
        case .lunge:
            return RaidShape(
                [
                    (.hips, 4, -16, 0), (.spine, 6, -18, 0), (.chest, 0, -18, 0), (.neck, -4, 24, 0), (.head, -4, 24, 0), (.armR, 34, 0, -16), (.foreR, -86, 0, 0), (.armL, -56, 0, 6),
                    (.foreL, -40, 0, 0), (.wingL, 0, -30, 10), (.wingR, 0, 30, -10),
                ], up: -0.06, ahead: -0.09)
        }
    }

    static func struck(_ form: RaidForm) -> RaidShape {
        switch form {
        case .slam:
            return RaidShape(
                [
                    (.hips, 14, 0, 0), (.spine, 20, 0, 0), (.chest, 22, 0, 0), (.neck, -18, 0, 0), (.head, -24, 0, 0), (.armL, -86, 0, -4), (.armR, -86, 0, 4), (.foreL, -8, 0, 0),
                    (.foreR, -8, 0, 0), (.wingL, 0, 26, -12), (.wingR, 0, -26, 12), (.tipL, 0, 18, 0), (.tipR, 0, -18, 0),
                ], up: -0.12, ahead: 0.05)
        case .sweep:
            return RaidShape(
                [
                    (.hips, 4, 12, 0), (.spine, 10, 22, 0), (.chest, 10, 30, 0), (.neck, -8, -22, 0), (.head, -8, -22, 0), (.shoulderR, 0, 12, 0), (.armR, -74, 0, 34), (.foreR, -12, 0, 0),
                    (.armL, 16, 0, 26), (.foreL, -30, 0, 0), (.wingL, 0, 24, -6), (.wingR, 0, -8, 6),
                ], up: -0.06, ahead: 0.04)
        case .stomp:
            return RaidShape(
                [
                    (.hips, 8, 0, -3), (.spine, 12, 0, 0), (.chest, 10, 0, 0), (.head, -14, 0, 0), (.armL, -10, 0, 24), (.armR, -10, 0, -24), (.foreL, -26, 0, 0), (.foreR, -26, 0, 0),
                    (.wingL, 0, 18, -10), (.wingR, 0, -18, 10),
                ], up: -0.07)
        case .call:
            return RaidShape(
                [
                    (.spine, -10, 0, 0), (.chest, -18, 0, 0), (.neck, -8, 0, 0), (.head, -8, 0, 0), (.shoulderL, 0, 0, 12), (.shoulderR, 0, 0, -12), (.armL, -58, 0, 84),
                    (.armR, -58, 0, -84), (.foreL, -24, 0, 0), (.foreR, -24, 0, 0), (.handL, -16, 0, 0), (.handR, -16, 0, 0), (.wingL, 0, -26, 24), (.wingR, 0, 26, -24),
                    (.tipL, 0, 0, 14), (.tipR, 0, 0, -14),
                ], up: 0.02)
        case .point:
            return RaidShape(
                [
                    (.spine, 6, 10, 0), (.chest, 6, 18, 0), (.neck, -4, -16, 0), (.head, -6, -14, 0), (.shoulderR, 0, 10, 0), (.armR, -94, 0, 6), (.foreR, -4, 0, 0), (.handR, -6, 0, 0),
                    (.armL, 12, 0, 18), (.foreL, -40, 0, 0),
                ], ahead: 0.03)
        case .breath:
            return RaidShape(
                [
                    (.hips, 5, 0, 0), (.spine, 14, 0, 0), (.chest, 16, 0, 0), (.neck, 8, 0, 0), (.head, -6, 0, 0), (.armL, 26, 0, 34), (.armR, 26, 0, -34), (.foreL, -24, 0, 0), (.foreR, -24, 0, 0),
                    (.wingL, 0, 22, 8), (.wingR, 0, -22, -8), (.neckB, 8, 0, 0), (.headB, -6, 0, 0),
                ], up: -0.05, ahead: 0.05)
        case .roar:
            return RaidShape(
                [
                    (.hips, -4, 0, 0), (.spine, -10, 0, 0), (.chest, -22, 0, 0), (.neck, -14, 0, 0), (.head, -18, 0, 0), (.shoulderL, 0, 0, 8), (.shoulderR, 0, 0, -8), (.armL, 6, 0, 62),
                    (.armR, 6, 0, -62), (.foreL, -46, 0, 0), (.foreR, -46, 0, 0), (.handL, -16, 0, 0), (.handR, -16, 0, 0), (.wingL, 0, -34, 26), (.wingR, 0, 34, -26), (.tipL, 0, 0, 20),
                    (.tipR, 0, 0, -20), (.neckB, -14, 0, 0), (.headB, -18, 0, 0),
                ], up: 0.02)
        case .lunge:
            return RaidShape(
                [
                    (.hips, 10, 12, 0), (.spine, 14, 14, 0), (.chest, 12, 18, 0), (.neck, -14, -20, 0), (.head, -14, -20, 0), (.armR, -92, 0, 4), (.foreR, -6, 0, 0), (.armL, 30, 0, 16),
                    (.foreL, -52, 0, 0), (.wingL, 0, 34, -8), (.wingR, 0, -34, 8),
                ], up: -0.09, ahead: 0.22)
        }
    }

    /// How a boss that means to fight stands.
    static let guarded = RaidShape(
        [
            (.spine, 5, 0, 0), (.chest, 5, 0, 0), (.neck, -3, 0, 0), (.head, -6, 0, 0), (.armL, -16, 0, 9), (.armR, -16, 0, -9), (.foreL, -26, 0, 0), (.foreR, -26, 0, 0), (.handL, -8, 0, 0),
            (.handR, -8, 0, 0),
        ], up: -0.022)

    /// How it hangs when it has had enough.
    static let broken = RaidShape(
        [
            (.hips, 10, 0, 0), (.spine, 20, 0, 4), (.chest, 18, 0, 3), (.neck, 14, 0, 0), (.head, 22, 0, 6), (.armL, -24, 0, 4), (.armR, -34, 0, -4), (.foreL, -8, 0, 0), (.foreR, -14, 0, 0),
            (.wingL, 0, 14, -26), (.wingR, 0, -14, 26), (.tipL, 0, 10, -20), (.tipR, 0, -10, 20), (.neckB, 14, 0, 0), (.headB, 22, 0, -6),
        ], up: -0.20)

    /// How it is thrown back by what ends it.
    static let thrown = RaidShape(
        [
            (.hips, -10, 0, 0), (.spine, -18, 6, 0), (.chest, -22, 6, 0), (.neck, -16, 0, 0), (.head, -22, 0, 0), (.armL, -40, 0, 66), (.armR, -20, 0, -74), (.foreL, -30, 0, 0),
            (.foreR, -40, 0, 0), (.wingL, 0, -30, 26), (.wingR, 0, 30, -26), (.neckB, -16, 0, 0), (.headB, -20, 0, 0),
        ], up: 0.01, ahead: -0.06)
}
