import Foundation

/// Something the fight throws about once: fixed to its moment, its place and its colour when it is
/// made, so what it looks like at any instant is worked out from the clock alone.
struct ColosseumSpark: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// A blade's crescent.
        case slash
        /// Light and flying sparks where a blow lands.
        case impact
        /// A small bolt from `a` to `b`.
        case bolt
        /// Power let go straight at somebody, held a moment.
        case beam
        /// Fire out of the sky on to `b`.
        case comet
        /// Up into the sky, where it bursts.
        case rocket
        /// A ring running out over the ground.
        case ring
        case dust
        /// The crystal round a waiting agent, broken.
        case shatter
        case petals
        /// Letters drawn in from `a` to `b`.
        case runes
        case embers
        /// A call going off in the hands that made it.
        case burst
        /// A ring of fire round somebody being tried.
        case flames
        /// Light drawn up out of the ground.
        case mend

        /// Whether it goes from one place to another, however small the window.
        var crosses: Bool {
            switch self {
            case .slash, .bolt, .beam, .comet, .rocket: return true
            case .impact, .ring, .shatter, .runes, .burst, .dust, .petals, .embers, .flames, .mend: return false
            }
        }

        /// Whether it crosses the screen rather than hangs, drifts or burns where it is.
        var isSwift: Bool {
            switch self {
            case .slash, .impact, .bolt, .beam, .comet, .rocket, .ring, .shatter, .runes, .burst: return true
            case .dust, .petals, .embers, .flames, .mend: return false
            }
        }
    }

    var kind: Kind
    var start: Double
    var duration: Double
    var a: ColosseumPoint
    var b: ColosseumPoint
    var size: Double
    var tint: SIMD3<Float>
    var dir: Double
    var seed: UInt64
    /// Whether it passes behind the islands.
    var isBehind: Bool

    var end: Double { start + duration }

    static let cap = 140
}

/// Something said in the fight itself, beside the blow it belongs to.
struct ColosseumSaying: Sendable, Equatable {
    enum Tone: Sendable, Equatable { case plus, minus, plain, own, fail, win }

    var text: String
    var tone: Tone
}

struct ColosseumCallout: Sendable, Equatable {
    var saying: ColosseumSaying
    /// The colour of whoever's blow it was.
    var tint: SIMD3<Float>
    /// The fighter whose head it stays over wherever that goes; nil for one that stands where it is.
    var owner: String?
    /// Where its middle is, from its owner's feet if it has one.
    var at: ColosseumPoint
    var start: Double
    var duration: Double
    /// Against the size it was set at.
    var scale: Double
    /// How far it drifts to the side as it rises, in points.
    var drift: Double
    var width: Double
    var height: Double

    func box(at time: Double) -> ColosseumRect {
        let k = (time - start) / duration
        return ColosseumRect(
            x: at.x - width / 2 + drift * k, y: at.y - height / 2 - height * 0.9 * ColosseumMath.easeOut(k), width: width,
            height: height)
    }
}

/// A blow arriving at an island, whose agent turns it aside.
struct ColosseumBlow: Sendable, Equatable {
    var time: Double
    var slot: Int
    /// Where it came from, for the side the shield flares on.
    var from: ColosseumPoint
    var strength: Double

    static let lasts = 0.6
}

/// The crowd answering something that happened, in the colour of whoever did it.
struct ColosseumCheer: Sendable, Equatable {
    var start: Double
    var strength: Double
    var tint: SIMD3<Float>
    var seed: UInt64

    static let lasts = 2.2
}

/// A blow the grass feels: it leans away from it as the ring passes.
struct ColosseumShock: Sendable, Equatable {
    var time: Double
    var at: ColosseumPoint
    var strength: Double

    static let lasts = 1.3
}
