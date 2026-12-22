import Foundation

/// What a boss is made of, which is what its steps, its blows and its voice sound like.
public enum RaidFamily: String, CaseIterable, Sendable, Codable {
    case stone, slime, straw, ogre, machine, demon, sorcerer, serpent, knight, titan, dragon, porcelain, duck
}

/// What a spell is made of.
public enum RaidElement: String, CaseIterable, Sendable, Codable {
    case fire, ice, thunder, light, dark, wind
}

/// An effect of the raid, by what happens in it. Every one is a file of the raid's art,
/// `effects/<name>.ogg`, with its takes laid end to end in equal shares of it; a cue with several
/// never plays the same one twice running.
public enum RaidCue: Hashable, Sendable {
    case swingLight, swingHeavy
    case hitLight, hitHeavy, hitCritical
    case block
    case arrowLoose, arrowLand
    case cast(RaidElement)
    case impact(RaidElement)
    case heal, buff
    case volley
    case summon
    case staggerBreak
    case bossStep(RaidFamily)
    case bossSlam(RaidFamily)
    case bossRoar(RaidFamily)
    case bossCharge, bossDeath, phaseChange
    case bombPlant, bombBeep, bombDefused, bombBlast
    case limitCharge, limitRelease
    case freeze, shatter
    case portal
    case rallyPerfect, rallyGood, rallyMiss
    case uiMove, uiAccept, uiBack

    /// The cues every fight can call for, in the order they are made ready.
    public static let common: [RaidCue] =
        [
            .uiMove, .uiAccept, .uiBack, .portal, .hitLight, .hitHeavy, .swingLight, .swingHeavy, .volley, .arrowLoose,
            .arrowLand, .block, .hitCritical, .rallyPerfect, .rallyGood, .rallyMiss,
        ] + RaidElement.allCases.flatMap { [.cast($0), .impact($0)] } + [
            .heal, .buff, .freeze, .shatter, .summon, .bossCharge, .staggerBreak, .limitCharge, .limitRelease,
            .phaseChange, .bossDeath, .bombPlant, .bombBeep, .bombDefused, .bombBlast,
        ]

    /// What one boss adds to them.
    public static func of(_ family: RaidFamily) -> [RaidCue] {
        [.bossStep(family), .bossSlam(family), .bossRoar(family)]
    }

    public static let all: [RaidCue] = common + RaidFamily.allCases.flatMap(of)

    /// What it is called in the raid's art and in a script.
    public var name: String {
        switch self {
        case .swingLight: "swing-light"
        case .swingHeavy: "swing-heavy"
        case .hitLight: "hit-light"
        case .hitHeavy: "hit-heavy"
        case .hitCritical: "hit-critical"
        case .block: "block"
        case .arrowLoose: "arrow-loose"
        case .arrowLand: "arrow-land"
        case .cast(let element): "cast-\(element.rawValue)"
        case .impact(let element): "impact-\(element.rawValue)"
        case .heal: "heal"
        case .buff: "buff"
        case .volley: "volley"
        case .summon: "summon"
        case .staggerBreak: "stagger-break"
        case .bossStep(let family): "step-\(family.rawValue)"
        case .bossSlam(let family): "slam-\(family.rawValue)"
        case .bossRoar(let family): "roar-\(family.rawValue)"
        case .bossCharge: "boss-charge"
        case .bossDeath: "boss-death"
        case .phaseChange: "phase-change"
        case .bombPlant: "bomb-plant"
        case .bombBeep: "bomb-beep"
        case .bombDefused: "bomb-defused"
        case .bombBlast: "bomb-blast"
        case .limitCharge: "limit-charge"
        case .limitRelease: "limit-release"
        case .freeze: "freeze"
        case .shatter: "shatter"
        case .portal: "portal"
        case .rallyPerfect: "rally-perfect"
        case .rallyGood: "rally-good"
        case .rallyMiss: "rally-miss"
        case .uiMove: "ui-move"
        case .uiAccept: "ui-accept"
        case .uiBack: "ui-back"
        }
    }

    private static let named: [String: RaidCue] = Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })

    public init?(name: String) {
        guard let cue = Self.named[name] else { return nil }
        self = cue
    }

    /// How many takes of it there are.
    public var takes: Int {
        switch self {
        case .hitLight, .volley: 4
        case .swingLight, .swingHeavy, .hitHeavy, .block, .arrowLoose, .arrowLand, .bossStep: 3
        case .hitCritical, .bossSlam, .impact, .shatter: 2
        default: 1
        }
    }

    public var file: String { "effects/\(name).ogg" }

    /// Whether it has notes in it. Those are only ever C, G and D, which lie in every key once moved
    /// by a semitone at most, and that is how the mixer plays them over whatever track is on.
    var isTuned: Bool {
        switch self {
        case .cast(.light), .impact(.light), .cast(.ice), .impact(.ice), .heal, .buff, .summon, .limitCharge,
            .limitRelease, .bombDefused, .portal, .freeze, .rallyPerfect, .rallyGood, .uiAccept, .uiBack:
            true
        default: false
        }
    }

    /// How far a play of it may wander in pitch, as a share, so a blow struck a hundred times is a
    /// hundred blows.
    var wander: Float {
        switch self {
        case .hitLight, .hitHeavy, .swingLight, .swingHeavy, .volley, .arrowLoose, .arrowLand, .block, .bossStep: 0.06
        case .hitCritical, .bossSlam, .impact, .cast, .shatter: 0.03
        case .bossRoar: 0.02
        default: 0
        }
    }

    /// How many of it may begin within the same twentieth of a second: a row of soldiers striking
    /// on one beat is a patter, not one blow forty times as loud.
    var crowd: Int {
        switch self {
        case .hitLight, .swingLight: 4
        case .hitHeavy, .swingHeavy, .arrowLoose, .arrowLand, .volley, .block: 3
        case .cast, .impact: 2
        default: 1
        }
    }
}
