import Foundation

/// The aura a prompt box wears at its chat's power: the face's own, worn quietly, as a band of
/// polished metal turning round the box's edge with a glow breathing under it, with small bolts of
/// lightning crackling along it at the second and third forms. The plain form wears none.
///
/// The ring itself never flashes: a whole border lighting up at once reads as an alarm, not as
/// power. Lightning is a few points of the ring at a time, and a transformation lands as a burst of
/// those bolts all the way round with the glow swelling under them.
public struct ComposerAuraLook: Sendable, Equatable {
    /// The bands of the metal round the edge, ending where they began so a turning gradient meets
    /// itself.
    public let metal: [FaceRGB]
    /// How strongly the ring is lit at the height of its breath: a quiet echo of the face's aura,
    /// never a frame louder than the words inside it.
    public let strength: Double
    /// Seconds for one turn of the metal and for one breath of the glow, never a multiple of each
    /// other, so the two never lock into a beat.
    public let turn: Double
    public let breath: Double
    /// The dimmest the breath goes, as a share of `strength`.
    public let floor: Double
    /// Bolts of lightning a second along the ring at rest, none for a form without lightning.
    public let crackles: Double
    /// A bolt's white-hot line and the light it throws round it.
    public let bolt: FaceRGB
    public let boltGlow: FaceRGB
    /// How many bolts the transformation into this form throws round the ring on its impact.
    public let burstBolts: Int

    public static func of(_ form: AuraForm) -> ComposerAuraLook? {
        let gold: [FaceRGB] = [
            FaceRGB(0.72, 0.45, 0.02), FaceRGB(1, 0.86, 0.3), FaceRGB(1, 0.98, 0.78), FaceRGB(0.95, 0.68, 0.06),
            FaceRGB(0.62, 0.38, 0.02), FaceRGB(1, 0.9, 0.45), FaceRGB(0.72, 0.45, 0.02),
        ]
        let spark = FaceRGB(1, 0.98, 0.86), sparkGlow = FaceRGB(1, 0.76, 0.16)
        let lightning = FaceRGB(0.94, 0.98, 1), lightningGlow = FaceRGB(0.45, 0.72, 1)
        switch form {
        case .plain:
            return nil
        case .gold:
            return ComposerAuraLook(
                metal: gold, strength: 0.55, turn: 9, breath: 2.3, floor: 0.6, crackles: 0,
                bolt: spark, boltGlow: sparkGlow, burstBolts: 8)
        case .charged:
            return ComposerAuraLook(
                metal: gold, strength: 0.65, turn: 7, breath: 1.9, floor: 0.6, crackles: 1.3,
                bolt: lightning, boltGlow: lightningGlow, burstBolts: 11)
        case .towering:
            return ComposerAuraLook(
                metal: gold, strength: 0.75, turn: 5.5, breath: 1.5, floor: 0.55, crackles: 2.6,
                bolt: lightning, boltGlow: lightningGlow, burstBolts: 14)
        case .crimson:
            return ComposerAuraLook(
                metal: AuraTransformation.of(.crimson)?.edge?.metal ?? gold, strength: 0.6, turn: 11, breath: 3.1,
                floor: 0.62, crackles: 0, bolt: FaceRGB(1, 0.92, 0.92), boltGlow: FaceRGB(1, 0.2, 0.4),
                burstBolts: 12)
        case .azure:
            return ComposerAuraLook(
                metal: AuraTransformation.of(.azure)?.edge?.metal ?? gold, strength: 0.85, turn: Ultracode.auraTurnSeconds,
                breath: Ultracode.auraBreathSeconds, floor: Ultracode.auraBreathFloor, crackles: 0,
                bolt: FaceRGB(1, 1, 1), boltGlow: FaceRGB(0.3, 0.7, 1), burstBolts: 16)
        }
    }

    /// Where the metal's bands stand and how brightly the ring burns `time` seconds in, read off the
    /// clock for a client that paints its own frames.
    public func sample(at time: Double) -> (phase: Double, glow: Double) {
        let phase = (time / turn).truncatingRemainder(dividingBy: 1)
        let breathing = (time / (breath * 2)).truncatingRemainder(dividingBy: 1)
        let eased = 0.5 - 0.5 * cos(breathing * 2 * .pi)
        return (phase < 0 ? phase + 1 : phase, strength * (floor + (1 - floor) * eased))
    }

    /// Seconds before the crackling at rest repeats itself: long enough that nobody follows one
    /// bolt round, and a multiple of neither the turn nor the breath.
    public static let crackleSeconds = 5.3

    /// The bolts struck along the ring at rest over one `crackleSeconds`, each where and when it
    /// is struck, spread so no two land on top of each other.
    public var crackling: [ComposerSpark] {
        guard crackles > 0 else { return [] }
        let count = max(1, Int((crackles * Self.crackleSeconds).rounded()))
        let slot = Self.crackleSeconds / Double(count)
        let latest = Self.crackleSeconds - ComposerSpark.life - 0.01
        return (0..<count).map { index in
            let born = min(latest, max(0.01, slot * (Double(index) + 0.1 + 0.6 * ComposerSpark.unit(index, 1))))
            let forks = ComposerSpark.unit(index, 4) < 0.6
            return ComposerSpark(
                born: born, at: (Double(index) * 0.382 + 0.2 * ComposerSpark.unit(index, 2)).truncatingRemainder(dividingBy: 1),
                length: 16 + 16 * ComposerSpark.unit(index, 3),
                reach: forks ? (6 + 6 * ComposerSpark.unit(index, 5)) * (crackles > 2 ? 1.3 : 1) : 0,
                seed: index)
        }
    }

    /// The bolts alight `time` seconds in, each with how bright it is, for a client that paints its
    /// own frames.
    public func crackling(at time: Double) -> [(spark: ComposerSpark, light: Double)] {
        let within = time - Foundation.floor(time / Self.crackleSeconds) * Self.crackleSeconds
        return crackling.compactMap { spark in
            let light = spark.light(at: within)
            return light > 0 ? (spark, light) : nil
        }
    }

    /// The bolts a transformation into this form throws all the way round the ring on its impact,
    /// struck within a tenth of a second of each other, counted from the impact.
    public var burst: [ComposerSpark] {
        (0..<burstBolts).map { index in
            let seed = 101 + index
            let spread = (ComposerSpark.unit(seed, 7) - 0.5) * 0.7
            return ComposerSpark(
                born: 0.01 + 0.09 * ComposerSpark.unit(seed, 6),
                at: ((Double(index) + 0.5 + spread) / Double(burstBolts)).truncatingRemainder(dividingBy: 1),
                length: 20 + 14 * ComposerSpark.unit(seed, 3), reach: 9 + 6 * ComposerSpark.unit(seed, 5),
                seed: seed)
        }
    }

    /// A bolt's line and the light round it on a canvas that is `dark` or not: white-hot reads on
    /// a dark canvas, and on a light one the line takes the light's own colour, deepened, so it
    /// stays lightning rather than vanishing into the page.
    public func boltInk(dark: Bool) -> (line: FaceRGB, light: FaceRGB) {
        guard !dark else { return (bolt, boltGlow) }
        return (FaceRGB(boltGlow.red * 0.6, boltGlow.green * 0.6, boltGlow.blue * 0.6), boltGlow)
    }

    /// When the last of a burst has gone out, counted from the impact.
    public var burstSeconds: Double { (burst.map(\.born).max() ?? 0) + ComposerSpark.life }
}

/// One bolt of lightning on a prompt box's ring: a jagged line crawling a short way along the ring
/// across its edge, sometimes with a fork leaping out of it, lit for an instant, out for a flicker
/// and lit again before it is gone, the way a spark of real lightning flickers.
public struct ComposerSpark: Sendable, Equatable {
    /// When it is struck, in seconds from the start of whatever it belongs to.
    public let born: Double
    /// Where on the ring, as a share of the way round from the middle of the bottom.
    public let at: Double
    /// How far it crawls along the ring, in points.
    public let length: Double
    /// How far its fork leaps out of the ring, in points; none at zero.
    public let reach: Double
    let seed: Int

    /// How long a bolt is alight.
    public static let life = 0.15

    /// How lit a bolt is from the moment it is struck: on, a flicker almost out, on again, fading.
    static let flicker: [(since: Double, light: Double)] = [
        (0, 1), (0.045, 1), (0.05, 0.2), (0.075, 0.2), (0.08, 0.9), (0.11, 0.9), (life, 0),
    ]

    /// How lit it is `time` seconds into whatever it belongs to.
    public func light(at time: Double) -> Double {
        let since = time - born
        guard since >= 0, since < Self.life else { return 0 }
        for (index, key) in Self.flicker.enumerated().dropFirst() where since <= key.since {
            let previous = Self.flicker[index - 1]
            let share = (since - previous.since) / max(key.since - previous.since, 1e-9)
            return previous.light + (key.light - previous.light) * share
        }
        return 0
    }

    /// Its flicker as keyframes over a loop of `period` seconds it was struck within, for a client
    /// that hands the flicker to its compositor: times as shares of the period, dark before and
    /// after.
    public func keys(period: Double) -> [(time: Double, light: Double)] {
        guard period > 0 else { return [] }
        let lead = max(0, born - 0.001) / period
        let lit = Self.flicker.map { (min(1, (born + $0.since) / period), $0.light) }
        return [(0, 0), (lead, 0)] + lit + [(1, 0)]
    }

    /// The bolt's lines on `loop`, each a run of points in the loop's own coordinates: the jagged
    /// crawl along the edge, then the fork leaping out of it, `leaping` times as far, which a client
    /// whose drawing ends at the box's edge turns inward with a negative share.
    public func strokes(on loop: EdgeLoop, leaping: Double = 1) -> [[(x: Double, y: Double)]] {
        let total = loop.perimeter
        guard total > 0 else { return [] }
        let half = length / 2 / total
        let joints = 5
        let crawl: [(x: Double, y: Double)] = (0...joints).map { joint in
            let share = at - half + 2 * half * Double(joint) / Double(joints)
            let place = loop.point(at: share), out = loop.outward(at: share)
            let side: Double = joint.isMultiple(of: 2) ? 1 : -1
            let jag = joint == 0 || joint == joints ? 0 : side * (1.5 + 3 * Self.unit(seed, 10 + joint))
            return (place.x + out.x * jag, place.y + out.y * jag)
        }
        guard reach > 0 else { return [crawl] }
        let root = crawl[2], out = loop.outward(at: at)
        let kink = (Self.unit(seed, 21) - 0.5) * 9
        let fork: [(x: Double, y: Double)] = [
            root,
            (root.x + out.x * reach * leaping * 0.5 - out.y * kink, root.y + out.y * reach * leaping * 0.5 + out.x * kink),
            (root.x + out.x * reach * leaping + out.y * kink * 0.4, root.y + out.y * reach * leaping - out.x * kink * 0.4),
        ]
        return [crawl, fork]
    }

    /// A number from 0 to 1 that is always the same for the same `index` and `salt`.
    static func unit(_ index: Int, _ salt: Int) -> Double {
        let x = sin(Double(index) * 12.9898 + Double(salt) * 78.233 + 0.5) * 43758.5453
        return x - Foundation.floor(x)
    }
}
