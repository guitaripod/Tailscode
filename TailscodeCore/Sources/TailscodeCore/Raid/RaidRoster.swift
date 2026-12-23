import Foundation

/// Everything a raid fights. What each of them is kept under and called in a file is its raw value.
public enum RaidBoss: String, CaseIterable, Codable, Sendable {
    case regression, leak, creep, conflict, zeroday, daemon, sudo, loop, legacy, panic, deadline, null, duck

    /// The ones that come in turn; the last is only met by chance.
    static let round: [RaidBoss] = allCases.filter { $0 != .duck }

    public var title: String {
        switch self {
        case .regression: return "Regression"
        case .leak: return "Memory Leak"
        case .creep: return "Scope Creep"
        case .conflict: return "Merge Conflict"
        case .zeroday: return "Zero-Day"
        case .daemon: return "The Daemon"
        case .sudo: return "Lord Sudo"
        case .loop: return "Infinite Loop"
        case .legacy: return "Legacy"
        case .panic: return "Kernel Panic"
        case .deadline: return "Deadline"
        case .null: return "Null"
        case .duck: return "The Rubber Duck"
        }
    }

    /// The line under its name as it comes in.
    public var epithet: String {
        switch self {
        case .regression: return Localized.text("It was fixed once already")
        case .leak: return Localized.text("Grows for as long as you let it")
        case .creep: return Localized.text("Only one more small thing")
        case .conflict: return Localized.text("Both heads are right")
        case .zeroday: return Localized.text("Nobody was told")
        case .daemon: return Localized.text("It was running all along")
        case .sudo: return Localized.text("Asks for nothing twice")
        case .loop: return Localized.text("It lies round the world")
        case .legacy: return Localized.text("Nobody remembers why it works")
        case .panic: return Localized.text("It could pop at any moment")
        case .deadline: return Localized.text("It was always this close")
        case .null: return Localized.text("There is nothing there")
        case .duck: return Localized.text("It listens")
        }
    }

    var traits: RaidTraits { RaidTraits.of(self) }
}

/// How a boss moves, which decides what its attacks look like on it.
enum RaidBuild: Sendable, Equatable {
    /// Two arms, two legs that stay where they are put.
    case walker
    /// Two arms over a skirt or a robe, off the ground or sliding over it.
    case drifter
    /// Arms on a mound.
    case mound
    /// A long body that rises out of the ground.
    case serpent
    /// Wings, a neck and a tail.
    case dragon
    /// A toy.
    case toy
}

/// How it comes in.
enum RaidArrival: Sendable, Equatable { case walks, drops, rises, descends }

/// What a boss does with itself when it attacks.
enum RaidForm: Sendable, Equatable {
    /// Both arms up and down on the ground in front of it.
    case slam
    /// One arm across from one side to the other.
    case sweep
    /// A foot, or its whole weight.
    case stomp
    /// Arms out, and what it calls comes down somewhere.
    case call
    /// One arm out at somebody.
    case point
    /// Something let out of its mouth or its chest.
    case breath
    /// Leans in and lets go of everything it has.
    case roar
    /// Its whole body forward and back.
    case lunge
}

/// Where an attack lands and how that is marked on the floor beforehand.
enum RaidReach: Sendable, Equatable {
    /// A circle in front of it, of this radius, so far out.
    case ahead(radius: Float, out: Float)
    /// All of the ground near it.
    case around(radius: Float)
    /// A lane from it over the army, this wide.
    case lane(width: Float)
    /// So many small circles all over the army.
    case rain(count: Int, radius: Float)
    /// One place where somebody stands.
    case one(radius: Float)
}

/// One of a boss's own moves. None of it touches an agent: soldiers are thrown about and get up.
struct RaidAttack: Sendable, Equatable {
    var name: String
    var form: RaidForm
    var reach: RaidReach
    var element: RaidElement
    /// Beats from when its name appears to when it lands, and how often it lands, a half beat apart.
    var windup: Double
    var times = 1
    /// How hard it throws what it lands on, and how far the ground shakes.
    var force: Float = 1
    /// What else happens with it.
    var trick: RaidTrick?
}

/// What a boss does to the fight itself.
enum RaidTrick: Sendable, Equatable {
    /// The lamps go out for a while.
    case dark
    /// Everybody is pushed to the front of the pit.
    case push
    /// Half of it fights the other half.
    case quarrel
    /// A bomb is set, and forty seconds are counted down.
    case bomb
    /// It goes where it cannot be seen, and comes back behind a blow.
    case hide
    /// It lets nothing through for a while.
    case ward
    /// It comes a step closer.
    case near
    /// Something is healed of it.
    case mend
}

/// What there is to know of a boss before it moves.
struct RaidTraits: Sendable {
    typealias Light = SIMD3<Float>

    var family: RaidFamily
    var build: RaidBuild
    var entrance: RaidArrival
    /// What is played while it is fought.
    var track: RaidTrack
    var element: RaidElement
    /// How tall it stands, in units, where its model stands as tall as it was made.
    var tall: Float
    /// How much wider than tall the room it needs is.
    var wide: Float = 1
    /// How far off the ground it hangs.
    var hover: Float = 0
    /// How it is turned when it is seen from the side of the fight, in turns of a circle's radius.
    var side: Float = 0.42
    /// What glows in its floor and its eyes, the light behind it, and what is far away in its fog.
    var glow: Light
    var rim: Light
    var fog: Light
    var stone: Light
    /// How bright what glows of it is.
    var shine: Float = 2.4
    /// What drifts through the air: sparks 0, ash 1, bubbles 2, petals 3, signs 4, rain 5.
    var air: Int
    /// What it does in turn, and what it adds in its second and third phase.
    var attacks: [[RaidAttack]]

    static func of(_ boss: RaidBoss) -> RaidTraits {
        switch boss {
        case .regression:
            return RaidTraits(
                family: .stone, build: .walker, entrance: .walks, track: .battle, element: .wind, tall: 4.6, wide: 1.05,
                glow: Light(0.20, 1.0, 0.52), rim: Light(0.42, 0.80, 1.0), fog: Light(0.030, 0.052, 0.060), stone: Light(0.36, 0.36, 0.37), air: 1,
                attacks: [
                    [
                        RaidAttack(name: "Off By One", form: .sweep, reach: .ahead(radius: 3.0, out: 2.4), element: .wind, windup: 3),
                        RaidAttack(name: "Breaking Change", form: .slam, reach: .ahead(radius: 2.4, out: 2.7), element: .dark, windup: 4, force: 1.3),
                    ],
                    [RaidAttack(name: "Works On My Machine", form: .stomp, reach: .around(radius: 5.4), element: .wind, windup: 4, force: 1.2)],
                    [RaidAttack(name: "Reopen", form: .slam, reach: .ahead(radius: 2.8, out: 2.7), element: .light, windup: 4, times: 3, force: 1.2)],
                ])
        case .leak:
            return RaidTraits(
                family: .slime, build: .mound, entrance: .rises, track: .chrome, element: .dark, tall: 3.8, wide: 1.1,
                glow: Light(0.72, 0.30, 1.0), rim: Light(0.40, 1.0, 0.66), fog: Light(0.045, 0.026, 0.066), stone: Light(0.32, 0.30, 0.38), air: 2,
                attacks: [
                    [
                        RaidAttack(name: "Allocate", form: .slam, reach: .ahead(radius: 2.6, out: 2.6), element: .dark, windup: 4, trick: .mend),
                        RaidAttack(name: "Dangling Pointer", form: .point, reach: .one(radius: 1.0), element: .dark, windup: 3),
                    ],
                    [RaidAttack(name: "Fragmentation", form: .call, reach: .rain(count: 9, radius: 0.8), element: .dark, windup: 4)],
                    [RaidAttack(name: "Out of Memory", form: .roar, reach: .around(radius: 6.4), element: .dark, windup: 8, force: 1.5)],
                ])
        case .creep:
            return RaidTraits(
                family: .straw, build: .walker, entrance: .drops, track: .dread, element: .fire, tall: 4.4,
                glow: Light(1.0, 0.58, 0.14), rim: Light(0.66, 0.44, 1.0), fog: Light(0.052, 0.034, 0.030), stone: Light(0.38, 0.33, 0.29), air: 3,
                attacks: [
                    [
                        RaidAttack(name: "One More Thing", form: .point, reach: .one(radius: 1.0), element: .fire, windup: 3, times: 2),
                        RaidAttack(name: "While You're At It", form: .sweep, reach: .ahead(radius: 3.0, out: 2.4), element: .wind, windup: 3),
                    ],
                    [RaidAttack(name: "Lights Out", form: .call, reach: .around(radius: 5.8), element: .dark, windup: 4, force: 0.6, trick: .dark)],
                    [RaidAttack(name: "Nice To Have", form: .call, reach: .rain(count: 12, radius: 0.8), element: .fire, windup: 4)],
                ])
        case .conflict:
            return RaidTraits(
                family: .ogre, build: .walker, entrance: .walks, track: .clash, element: .thunder, tall: 4.7, wide: 1.1,
                glow: Light(0.24, 0.60, 1.0), rim: Light(1.0, 0.56, 0.20), fog: Light(0.036, 0.040, 0.060), stone: Light(0.37, 0.35, 0.34), air: 0,
                attacks: [
                    [
                        RaidAttack(name: "Ours", form: .sweep, reach: .ahead(radius: 3.0, out: 2.4), element: .ice, windup: 3),
                        RaidAttack(name: "Theirs", form: .slam, reach: .ahead(radius: 2.5, out: 2.7), element: .fire, windup: 3),
                    ],
                    [RaidAttack(name: "Both Modified", form: .roar, reach: .around(radius: 4.6), element: .thunder, windup: 4, force: 0.7, trick: .quarrel)],
                    [RaidAttack(name: "Force Merge", form: .slam, reach: .around(radius: 6.0), element: .thunder, windup: 5, times: 2, force: 1.5)],
                ])
        case .zeroday:
            return RaidTraits(
                family: .machine, build: .walker, entrance: .drops, track: .chrome, element: .thunder, tall: 4.6,
                glow: Light(1.0, 0.30, 0.16), rim: Light(0.50, 0.84, 1.0), fog: Light(0.034, 0.044, 0.056), stone: Light(0.33, 0.35, 0.38), air: 0,
                attacks: [
                    [
                        RaidAttack(name: "Payload", form: .point, reach: .lane(width: 1.5), element: .fire, windup: 4, times: 2),
                        RaidAttack(name: "Exploit", form: .lunge, reach: .ahead(radius: 2.5, out: 2.8), element: .thunder, windup: 3),
                    ],
                    [RaidAttack(name: "Plant the Bomb", form: .slam, reach: .one(radius: 0.9), element: .fire, windup: 4, force: 0.7, trick: .bomb)],
                    [RaidAttack(name: "Privilege Escalation", form: .roar, reach: .around(radius: 6.2), element: .thunder, windup: 6, force: 1.5)],
                ])
        case .daemon:
            return RaidTraits(
                family: .demon, build: .walker, entrance: .rises, track: .dread, element: .fire, tall: 4.8, wide: 1.3,
                glow: Light(1.0, 0.36, 0.08), rim: Light(1.0, 0.46, 0.18), fog: Light(0.060, 0.026, 0.018), stone: Light(0.33, 0.28, 0.27), shine: 3.2, air: 0,
                attacks: [
                    [
                        RaidAttack(name: "Fork", form: .sweep, reach: .ahead(radius: 3.0, out: 2.4), element: .fire, windup: 3, times: 2),
                        RaidAttack(name: "Core Dump", form: .breath, reach: .lane(width: 1.8), element: .fire, windup: 4, force: 1.2),
                    ],
                    [RaidAttack(name: "Background Process", form: .lunge, reach: .ahead(radius: 2.8, out: 2.8), element: .dark, windup: 6, force: 1.3, trick: .hide)],
                    [RaidAttack(name: "Orphaned", form: .call, reach: .rain(count: 14, radius: 0.85), element: .fire, windup: 5, force: 1.2)],
                ])
        case .sudo:
            return RaidTraits(
                family: .sorcerer, build: .drifter, entrance: .descends, track: .dread, element: .dark, tall: 4.6,
                glow: Light(0.80, 0.24, 1.0), rim: Light(0.62, 0.52, 1.0), fog: Light(0.042, 0.022, 0.066), stone: Light(0.32, 0.29, 0.37), air: 4,
                attacks: [
                    [
                        RaidAttack(name: "Force Push", form: .point, reach: .lane(width: 4.4), element: .dark, windup: 4, force: 1.6, trick: .push),
                        RaidAttack(name: "chmod 000", form: .call, reach: .rain(count: 9, radius: 0.85), element: .ice, windup: 4),
                    ],
                    [RaidAttack(name: "Permission Denied", form: .call, reach: .around(radius: 3.4), element: .light, windup: 4, force: 0.8, trick: .ward)],
                    [RaidAttack(name: "rm -rf /", form: .roar, reach: .around(radius: 6.6), element: .dark, windup: 8, force: 1.7)],
                ])
        case .loop:
            return RaidTraits(
                family: .serpent, build: .serpent, entrance: .rises, track: .battle, element: .ice, tall: 5.0, wide: 1.2,
                glow: Light(0.20, 0.86, 1.0), rim: Light(0.36, 0.72, 1.0), fog: Light(0.022, 0.050, 0.068), stone: Light(0.30, 0.36, 0.39), air: 5,
                attacks: [
                    [
                        RaidAttack(name: "While True", form: .lunge, reach: .ahead(radius: 2.5, out: 2.9), element: .ice, windup: 3),
                        RaidAttack(name: "While True", form: .lunge, reach: .ahead(radius: 2.5, out: 2.9), element: .ice, windup: 2),
                    ],
                    [RaidAttack(name: "Recursion", form: .breath, reach: .lane(width: 1.8), element: .ice, windup: 4, times: 3)],
                    [RaidAttack(name: "Stack Overflow", form: .roar, reach: .around(radius: 6.4), element: .ice, windup: 6, force: 1.5)],
                ])
        case .legacy:
            return RaidTraits(
                family: .knight, build: .walker, entrance: .walks, track: .dread, element: .fire, tall: 4.7,
                glow: Light(1.0, 0.46, 0.12), rim: Light(0.86, 0.80, 0.72), fog: Light(0.052, 0.046, 0.042), stone: Light(0.38, 0.35, 0.32), air: 1,
                attacks: [
                    [
                        RaidAttack(name: "Technical Debt", form: .slam, reach: .ahead(radius: 2.4, out: 2.7), element: .fire, windup: 4, force: 1.2),
                        RaidAttack(name: "Deprecated", form: .sweep, reach: .ahead(radius: 3.0, out: 2.4), element: .wind, windup: 3),
                    ],
                    [RaidAttack(name: "Do Not Touch", form: .stomp, reach: .around(radius: 5.2), element: .fire, windup: 4, force: 1.2)],
                    [RaidAttack(name: "End of Life", form: .slam, reach: .around(radius: 6.2), element: .fire, windup: 6, times: 2, force: 1.5)],
                ])
        case .panic:
            return RaidTraits(
                family: .titan, build: .walker, entrance: .drops, track: .clash, element: .thunder, tall: 4.6, wide: 1.1,
                glow: Light(0.46, 1.0, 0.30), rim: Light(0.62, 1.0, 0.60), fog: Light(0.028, 0.050, 0.034), stone: Light(0.35, 0.36, 0.33), shine: 3.0, air: 0,
                attacks: [
                    [
                        RaidAttack(name: "Segmentation Fault", form: .slam, reach: .ahead(radius: 2.5, out: 2.7), element: .thunder, windup: 3, times: 2),
                        RaidAttack(name: "Stack Trace", form: .breath, reach: .lane(width: 1.7), element: .thunder, windup: 4, force: 1.3),
                    ],
                    [RaidAttack(name: "Not Syncing", form: .roar, reach: .around(radius: 5.4), element: .thunder, windup: 4, force: 1.2)],
                    [RaidAttack(name: "Blue Screen", form: .breath, reach: .lane(width: 3.4), element: .ice, windup: 8, force: 1.8)],
                ])
        case .deadline:
            return RaidTraits(
                family: .dragon, build: .dragon, entrance: .descends, track: .clash, element: .fire, tall: 5.0, wide: 1.4,
                glow: Light(1.0, 0.22, 0.10), rim: Light(0.66, 0.70, 1.0), fog: Light(0.050, 0.026, 0.034), stone: Light(0.32, 0.30, 0.34), shine: 3.0, air: 0,
                attacks: [
                    [
                        RaidAttack(name: "Crunch", form: .lunge, reach: .ahead(radius: 2.4, out: 2.9), element: .dark, windup: 3, trick: .near),
                        RaidAttack(name: "End of Day", form: .breath, reach: .lane(width: 2.2), element: .fire, windup: 4, force: 1.3),
                    ],
                    [RaidAttack(name: "Moved Forward", form: .stomp, reach: .around(radius: 5.4), element: .wind, windup: 4, force: 1.3, trick: .near)],
                    [RaidAttack(name: "Yesterday", form: .call, reach: .rain(count: 15, radius: 0.95), element: .fire, windup: 6, force: 1.4)],
                ])
        case .null:
            return RaidTraits(
                family: .porcelain, build: .drifter, entrance: .descends, track: .ascension, element: .light, tall: 4.7, wide: 1.2, hover: 0.35,
                glow: Light(1.0, 0.82, 0.46), rim: Light(1.0, 0.90, 0.72), fog: Light(0.058, 0.052, 0.050), stone: Light(0.44, 0.42, 0.42), air: 3,
                attacks: [
                    [
                        RaidAttack(name: "Dereference", form: .point, reach: .one(radius: 1.1), element: .light, windup: 4),
                        RaidAttack(name: "Undefined", form: .call, reach: .rain(count: 10, radius: 0.85), element: .light, windup: 4),
                    ],
                    [RaidAttack(name: "Not a Number", form: .sweep, reach: .ahead(radius: 3.2, out: 2.6), element: .wind, windup: 3, times: 2)],
                    [RaidAttack(name: "Nothing At All", form: .roar, reach: .around(radius: 6.8), element: .light, windup: 8, force: 1.8)],
                ])
        case .duck:
            return RaidTraits(
                family: .duck, build: .toy, entrance: .drops, track: .battle, element: .ice, tall: 3.6, wide: 1.1,
                glow: Light(1.0, 0.86, 0.22), rim: Light(0.56, 0.86, 1.0), fog: Light(0.036, 0.052, 0.066), stone: Light(0.36, 0.38, 0.40), air: 2,
                attacks: [
                    [
                        RaidAttack(name: "Quack", form: .roar, reach: .ahead(radius: 2.8, out: 2.6), element: .wind, windup: 3),
                        RaidAttack(name: "Nod", form: .slam, reach: .ahead(radius: 2.2, out: 2.6), element: .ice, windup: 3),
                    ],
                    [RaidAttack(name: "Explain It To Me", form: .call, reach: .rain(count: 9, radius: 0.8), element: .ice, windup: 4)],
                    [RaidAttack(name: "Quack Quack", form: .roar, reach: .around(radius: 5.6), element: .wind, windup: 4, times: 2, force: 1.2)],
                ])
        }
    }

    /// What it may do in a phase, `0...2`: everything it did before, and what is new.
    func moves(in phase: Int) -> [RaidAttack] { attacks.prefix(phase + 1).flatMap { $0 } }
}
