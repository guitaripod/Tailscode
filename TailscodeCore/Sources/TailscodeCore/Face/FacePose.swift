import Foundation

/// What a living face acts out: one of seven poses, read from the badge the state already wears so
/// every surface that knows a state knows its pose, and a face that is told nothing sits idle.
public enum FacePose: Int, Sendable, CaseIterable, Hashable {
    case idle, thinking, working, waiting, done, error, asleep

    static let count = allCases.count

    /// The pose of a face wearing `icon`, or none, on a row that may have settled. A turn stopped
    /// for the person waits; one that waits its time dozes until it goes on; one that is turning something over (a retry, a compaction, a
    /// reconnect) works; a quiet mark on a settled row sleeps.
    public static func read(_ icon: ActivityIcon?, settled: Bool = false) -> FacePose {
        guard let icon else { return settled ? .asleep : .idle }
        if icon.symbol.hasPrefix("checkmark") { return .done }
        if case .hourglass = icon.motion { return .asleep }
        switch icon.tone {
        case .danger:
            return .error
        case .attention:
            if case .heartbeat = icon.motion { return .waiting }
            if case .still = icon.motion { return .waiting }
            return .working
        case .live:
            if icon.symbol == "brain" { return .thinking }
            return icon.motion.isAnimated ? .working : .idle
        case .quiet:
            return settled ? .asleep : .idle
        }
    }

    /// The power the pose gives off, `0` to `1`: a power level climbs while the agent works,
    /// holds while it waits on the person, gutters on a failure and is hidden once it sleeps.
    var charge: Double {
        switch self {
        case .idle, .done: return 0.4
        case .thinking: return 0.72
        case .working: return 1
        case .waiting: return 0.55
        case .error: return 0.2
        case .asleep: return 0
        }
    }

    /// How fast an aura's flames climb in the pose, against their pace hard at work: held almost
    /// still while the agent waits on the person.
    var pace: Double {
        switch self {
        case .idle, .done: return 0.45
        case .thinking: return 0.75
        case .working: return 1
        case .waiting: return 0.25
        case .error: return 0.6
        case .asleep: return 0
        }
    }
}

/// What stands in the notch cut from a face's lower corner.
public enum FaceBadge: Sendable, Hashable {
    case none
    /// Something new to read.
    case unread
    /// The chat waits for memory; the sand runs while it goes on by itself and stands once it does not.
    case hourglass(runs: Bool)

    public static func read(_ icon: ActivityIcon?, unread: Bool) -> FaceBadge {
        guard let icon, icon.symbol == Hourglass.symbol else { return unread ? .unread : .none }
        return .hourglass(runs: icon.motion.isAnimated)
    }

    public var isHourglass: Bool { self != .none && self != .unread }

    public var tone: ActivityTone { self == .hourglass(runs: false) ? .attention : .live }

    /// The mark's side on a face `side` across, and the disc cut round it, whose edges meet the
    /// square's lower corner. The hourglass is a picture where the dot is a point, so it takes more
    /// of the corner, and hangs a little past it on the smallest faces.
    public func measure(side: Double) -> (mark: Double, disc: Double) {
        switch self {
        case .none: return (0, 0)
        case .unread:
            let dot = max(7, (side * 0.24).rounded())
            return (dot, dot + 2 * max(2, (side * 0.055).rounded()))
        case .hourglass:
            let mark = max(12, (side * 0.38).rounded())
            return (mark, mark + 2 * max(1, (side * 0.03).rounded()))
        }
    }
}

/// The colours a face is drawn in, named by what they mean; each client resolves them from its own
/// theme, so a face is the theme's on every desk.
public enum FaceInk: Int, Sendable, CaseIterable, Hashable {
    /// The face's own colour: the main character's, else the corner's, else the dim register.
    case crest
    /// The main character's ink: its own colour, or `Palette.faceInk` where it is one ink.
    case hero
    /// The corner mark's ink.
    case corner
    case accent, accentDim, warn, danger, text, textDim, info, special
    /// A bead of sweat, the one blue every theme agrees a drop of water is.
    case sweat
    /// Ironwit's cast iron, and the orange of his fire, which are his in every theme.
    case iron, ember
}

extension Palette {
    /// What a character with no colour of its own is drawn in: the theme's text, brighter on a dark
    /// canvas, because tan or grey text is lost in the gold and blue its effort burns in.
    public var faceInk: String { isDark ? Contrast.blend(text, "#ffffff", 0.7) ?? text : text }
}

extension FaceInk {
    /// The one blue a bead of sweat or a whale's spout is, before it is held readable on a canvas.
    public static let sweatHex = "#3aa0ff"

    /// The colour of this ink in a theme's palette for a face wearing `crest`: the face's colour,
    /// the main character's and the corner's from the crest, everything else from the palette.
    public func hex(in palette: Palette, crest: AgentCrest?) -> String {
        switch self {
        case .crest: return crest?.hex(in: palette) ?? palette.textDim
        case .hero: return crest?.inksHero == true ? crest?.hero?.hex(in: palette) ?? palette.faceInk : palette.faceInk
        case .corner: return crest?.corner?.hex(in: palette) ?? palette.text
        case .accent: return palette.accent
        case .accentDim: return palette.accentDim
        case .warn: return palette.warn
        case .danger: return palette.danger
        case .text: return palette.text
        case .textDim: return palette.textDim
        case .info: return palette.info
        case .special: return palette.special
        case .sweat, .iron, .ember: return held(onCanvas: palette.canvas) ?? palette.text
        }
    }

    /// The sweat's blue held readable on `canvas`.
    public static func sweat(onCanvas canvas: String) -> String {
        FaceInk.sweat.held(onCanvas: canvas) ?? sweatHex
    }

    /// The hue an ink keeps in every theme: water's blue, Ironwit's iron and his fire's orange.
    public var fixedHex: String? {
        switch self {
        case .sweat: return FaceInk.sweatHex
        case .iron: return "#959bab"
        case .ember: return "#ff8a3c"
        default: return nil
        }
    }

    /// An ink that keeps its own hue, held readable on `canvas`.
    public func held(onCanvas canvas: String) -> String? {
        guard let hex = fixedHex else { return nil }
        return Contrast.adjusted(hex, on: canvas, ratio: Contrast.readable) ?? hex
    }
}
