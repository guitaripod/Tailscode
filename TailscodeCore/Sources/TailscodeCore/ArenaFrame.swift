import Foundation

/// A point on the arena, in points of the fight area, y growing down.
public struct ArenaPoint: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    func offset(_ dx: Double, _ dy: Double) -> ArenaPoint { ArenaPoint(x: x + dx, y: y + dy) }

    func distance(to other: ArenaPoint) -> Double { hypot(other.x - x, other.y - y) }

    static func mix(_ a: ArenaPoint, _ b: ArenaPoint, _ k: Double) -> ArenaPoint {
        ArenaPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
    }
}

/// The size of the area the fighters fight in; the roster is laid out beside it by the client.
public struct ArenaStage: Sendable, Equatable {
    public var width: Double
    public var height: Double
    /// Points along the top the client's own chrome covers, which the ground keeps clear of; the
    /// backdrop still reaches the edge. At most half the height.
    public var top: Double

    public init(width: Double, height: Double, top: Double = 0) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.top = min(max(0, top), self.height * 0.5)
    }
}

/// One drawn piece of the arena, in points of the fight area.
public enum ArenaShape: Sendable, Equatable {
    case ring(x: Double, y: Double, radius: Double, width: Double)
    case bloom(x: Double, y: Double, radius: Double)
    case dot(x: Double, y: Double, size: Double)
    /// An open line through the points, round-capped.
    case stroke([ArenaPoint], width: Double)
    /// A closed, filled outline.
    case fill([ArenaPoint])
}

/// A shape with the colour and brightness it is drawn in.
public struct ArenaPaint: Sendable, Equatable {
    public var shape: ArenaShape
    public var ink: WallInk
    public var alpha: Double
}

/// Words the arena says in the fight itself: the lines a hit added, a knockout, a call for the
/// person. `x`, `y` is the centre of the words.
public struct ArenaCallout: Sendable, Equatable {
    public enum Weight: Sendable, Equatable {
        /// What a move worked on, small, beside the hit.
        case hit
        /// An ending or a call for the person, large and heavy.
        case slam
    }

    public var text: String
    public var x: Double
    public var y: Double
    public var size: Double
    public var ink: WallInk
    public var alpha: Double
    public var weight: Weight
    /// Radians, for a slam that lands at an angle.
    public var tilt: Double
}

/// What a fighter is doing, named for the move its real work maps to.
public enum ArenaMove: String, Sendable, CaseIterable, Equatable {
    /// Between moves: pacing its ground, squaring up to a rival.
    case patrol
    /// An edit or a write: a three-hit combo at a rival.
    case strike
    /// A command run: a charged bolt.
    case cast
    /// A read or a search: a dash across the arena, looking.
    case scout
    /// A web search or fetch: shards from the sky.
    case volley
    /// A sub-agent or a workflow: a circle that calls its helpers in.
    case summon
    /// The plan updated: a banner planted.
    case rally
    /// A skill used: the aura flares.
    case flare
    /// Any other call: one quick hit.
    case jab
    /// A call that failed: the agent's own move blows up in its face.
    case backfire
    /// The conversation compacted: the window refills.
    case heal
    /// A session the arena has just seen: it drops in from above.
    case drop
    /// Thinking: floating, charging.
    case meditate
    /// Running, and nothing has arrived for a while.
    case guarding
    /// Waiting on the person: held in a crystal until someone answers.
    case frozen
    /// Waiting on the provider: dazed, stars round its head.
    case dazed
    /// Done: it celebrates, then cools and leaves.
    case victory
    /// Failed: down, and it stays down until the wall lets it go.
    case knockout
    /// Stopped: it bows out.
    case bow
    /// Its machine went away: a ghost of it waits.
    case ghost

    /// The word the roster says for the move, nil for the moves that only stand there.
    public var title: String? {
        switch self {
        case .strike: return Localized.text("Strike")
        case .cast: return Localized.text("Cast")
        case .scout: return Localized.text("Scout")
        case .volley: return Localized.text("Volley")
        case .summon: return Localized.text("Summon")
        case .rally: return Localized.text("Rally")
        case .flare: return Localized.text("Flare")
        case .jab: return Localized.text("Jab")
        case .backfire: return Localized.text("Backfire")
        case .heal: return Localized.text("Heal")
        case .drop: return Localized.text("Enters")
        case .frozen: return Localized.text("Needs you")
        case .knockout: return Localized.text("K.O.")
        case .victory: return Localized.text("Victory")
        case .patrol, .meditate, .guarding, .dazed, .bow, .ghost: return nil
        }
    }
}

/// A helper that fights at its agent's side: one of the session's sub-agents.
public struct ArenaMinionFrame: Sendable, Equatable, Identifiable {
    public let id: String
    public var x: Double
    public var y: Double
    public var size: Double
    public var facing: Double
    public var alpha: Double
    public var pose: FacePose
    public var face: FaceFrame
}

/// One fighter at a moment: where its feet are, how big its face is drawn and how it is bent.
public struct ArenaFighterFrame: Sendable, Equatable, Identifiable {
    public let id: String
    /// The roster slot the fighter owns while it is in the arena.
    public var slot: Int
    /// The middle of its feet.
    public var x: Double
    public var y: Double
    /// The side of the square the face is drawn in.
    public var size: Double
    /// `1` facing right, `-1` facing left.
    public var facing: Double
    public var scaleX: Double
    public var scaleY: Double
    /// Radians about the feet.
    public var tilt: Double
    public var alpha: Double
    public var pose: FacePose
    public var crest: AgentCrest?
    public var face: FaceFrame
    public var move: ArenaMove
    public var minions: [ArenaMinionFrame]
    /// The rectangle a press on the fighter lands in.
    public var hitBox: WallRect {
        WallRect(x: x - size * 0.6, y: y - size * 1.15, width: size * 1.2, height: size * 1.2)
    }
}

/// One slot of the roster along the arena's edge: who the fighter is, what its real work is right
/// now, and how much of its window is left, which is the only health a fighter has.
public struct ArenaCard: Sendable, Equatable, Identifiable {
    public let id: String
    public let slot: Int
    public let profileID: String
    public let sessionID: String
    public let name: String
    public let title: String
    /// What it is doing, in the wall's plain words.
    public let line: String
    public let status: String
    /// The share of the model's window still free, `0...1`; nil when the window is not known.
    public let health: Double?
    public let ink: WallInk
    public let crest: AgentCrest?
    public let needsYou: Bool
    public let move: ArenaMove
    /// `1` the moment a move starts, falling to `0`, for the card's flash.
    public let flash: Double
}

/// Everything the arena draws at one moment.
public struct ArenaFrame: Sendable, Equatable {
    public var stage: ArenaStage
    /// The ground and ledges, as filled outlines in the order to draw them.
    public var ground: [ArenaPaint]
    public var behind: [ArenaPaint]
    public var fighters: [ArenaFighterFrame]
    public var front: [ArenaPaint]
    public var callouts: [ArenaCallout]
    public var roster: [ArenaCard]
    public var headline: String
    /// How far the arena shakes this frame, in points.
    public var shakeX: Double
    public var shakeY: Double
    /// Whether the next frame can differ from this one, so a client stops its clock when not.
    public var moving: Bool

    public static let empty = ArenaFrame(
        stage: ArenaStage(width: 1, height: 1), ground: [], behind: [], fighters: [], front: [],
        callouts: [], roster: [], headline: "", shakeX: 0, shakeY: 0, moving: false)
}

/// What the arena tells the interface around it, a few times a second: the roster, where each
/// fighter stands for a press, and the headline.
public struct ArenaHUD: Sendable, Equatable {
    public let roster: [ArenaCard]
    public let fighters: [ArenaTarget]
    public let headline: String

    public static let empty = ArenaHUD(roster: [], fighters: [], headline: "")
}

/// A fighter's id and the rectangle a press on it lands in, in points.
public struct ArenaTarget: Sendable, Equatable {
    public let id: String
    public let box: WallRect
}

extension ArenaFrame {
    /// What this frame tells the interface around the arena.
    public var hud: ArenaHUD {
        ArenaHUD(
            roster: roster, fighters: fighters.map { ArenaTarget(id: $0.id, box: $0.hitBox) },
            headline: headline)
    }
}
