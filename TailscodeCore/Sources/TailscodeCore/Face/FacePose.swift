import Foundation

/// What a living face acts out: one of seven poses, read from the badge the state already wears so
/// every surface that knows a state knows its pose, and a face that is told nothing sits idle.
public enum FacePose: Int, Sendable, CaseIterable, Hashable {
    case idle, thinking, working, waiting, done, error, asleep

    /// The pose of a face wearing `icon`, or none, on a row that may have settled. A turn stopped
    /// for the person waits; one that is turning something over (a retry, a compaction, a
    /// reconnect) works; a quiet mark on a settled row sleeps.
    public static func read(_ icon: ActivityIcon?, settled: Bool = false) -> FacePose {
        guard let icon else { return settled ? .asleep : .idle }
        if icon.symbol.hasPrefix("checkmark") { return .done }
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

    /// The palette slot a tile in this pose is tinted with: the agent's own colour at rest, the
    /// quieter accent while it thinks, the accent while it works or has finished, warn while it
    /// waits on the person, danger on a failure, and the dim register asleep.
    public var tint: FaceInk {
        switch self {
        case .idle: return .crest
        case .thinking: return .accentDim
        case .working, .done: return .accent
        case .waiting: return .warn
        case .error: return .danger
        case .asleep: return .textDim
        }
    }

    /// Whether the pose is work in flight, whose tile sweeps a light around its border.
    var sweeps: Double {
        switch self {
        case .working: return 0.55
        case .thinking: return 0.3
        default: return 0
        }
    }

    /// Whether the pose asks for the person, which holds its border still and heavier, because
    /// attention never moves.
    var holds: Bool { self == .waiting || self == .error }
}

/// The colours a face is drawn in, named by what they mean; each client resolves them from its own
/// theme, so a face is the theme's on every desk.
public enum FaceInk: Int, Sendable, CaseIterable, Hashable {
    /// The face's own colour: the main character's, else the corner's, else the dim register.
    case crest
    /// The main character's ink: its own colour, or the canvas's text where it is one ink.
    case hero
    /// The corner mark's ink.
    case corner
    case accent, accentDim, warn, danger, text, textDim, info, special
    /// A bead of sweat, the one blue every theme agrees a drop of water is.
    case sweat
    /// Megatron's gunmetal, and the red of his visor, which are his in every theme.
    case steel, visor
}

extension FaceInk {
    /// The one blue a bead of sweat or a whale's spout is, before it is held readable on a canvas.
    public static let sweatHex = "#3aa0ff"

    /// The colour of this ink in a theme's palette for a face wearing `crest`: the face's colour,
    /// the main character's and the corner's from the crest, everything else from the palette.
    public func hex(in palette: Palette, crest: AgentCrest?) -> String {
        switch self {
        case .crest: return crest?.hex(in: palette) ?? palette.textDim
        case .hero: return crest?.inksHero == true ? crest?.hero?.hex(in: palette) ?? palette.text : palette.text
        case .corner: return crest?.corner?.hex(in: palette) ?? palette.text
        case .accent: return palette.accent
        case .accentDim: return palette.accentDim
        case .warn: return palette.warn
        case .danger: return palette.danger
        case .text: return palette.text
        case .textDim: return palette.textDim
        case .info: return palette.info
        case .special: return palette.special
        case .sweat, .steel, .visor: return held(onCanvas: palette.canvas) ?? palette.text
        }
    }

    /// The sweat's blue held readable on `canvas`.
    public static func sweat(onCanvas canvas: String) -> String {
        FaceInk.sweat.held(onCanvas: canvas) ?? sweatHex
    }

    /// The hue an ink keeps in every theme: water's blue, Megatron's gunmetal and his visor's red.
    public var fixedHex: String? {
        switch self {
        case .sweat: return FaceInk.sweatHex
        case .steel: return "#8d97a5"
        case .visor: return "#ff3b30"
        default: return nil
        }
    }

    /// An ink that keeps its own hue, held readable on `canvas`.
    public func held(onCanvas canvas: String) -> String? {
        guard let hex = fixedHex else { return nil }
        return Contrast.adjusted(hex, on: canvas, ratio: Contrast.readable) ?? hex
    }
}
