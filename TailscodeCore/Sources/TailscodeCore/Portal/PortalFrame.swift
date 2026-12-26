/// A ring running out through the portal's air from where something struck it.
public struct PortalRipple: Sendable, Equatable {
    public var x: Double
    public var y: Double
    /// Seconds since it struck.
    public var age: Double
    public var strength: Double
}

/// A portal at one instant, for whatever draws it. Positions are in the view's points.
public struct PortalFrame: Sendable, Equatable {
    /// Its own clock, which stands still when nothing may move.
    public var time = 0.0
    /// How long since the frame before.
    public var step = 0.0
    public var width = 0.0
    public var height = 0.0
    /// The opening as it stands now, and how round its corners are: half its height for a circle.
    public var box = ColosseumRect.zero
    public var corner = 0.0
    public var well = ColosseumPoint(x: 0, y: 0)
    public var temper = PortalTemper(seed: 0)
    /// How far it has turned, in turns, and how far what is in it has fallen.
    public var turn = 0.0
    public var fallen = 0.0
    public var stir = 0.0
    public var draw = 0.0
    public var glow = 0.0
    public var hush = 0.0
    public var melt = 0.0
    public var sketch = 0.0
    public var arc = 0.0
    public var progress = 0.0
    public var stream = 0.0
    public var orbit = 0.0
    public var drift = 0.0
    public var ember = 0.0
    public var backdrop = 0.0
    public var depth = 0.0
    /// The beat of the step that was just painted, dying away.
    public var pulse = 0.0
    /// The light of the opening or of the blow a picture lands with, dying away.
    public var flash = 0.0
    /// Sparks thrown out of it this instant.
    public var burst = 0.0
    /// How hard everything around it is drawn in, for the moment before it springs open or breaks.
    public var inhale = 0.0
    /// How much of the finished picture has come through, 0...1.
    public var reveal = 0.0
    /// The renders that wait beside it.
    public var beads = 0
    public var ripples: [PortalRipple] = []
    /// A finger in it: where, and how fast it goes in points a second. Nil when nobody touches it.
    public var finger: (at: ColosseumPoint, going: ColosseumPoint)?

    public static func == (one: PortalFrame, other: PortalFrame) -> Bool {
        one.time == other.time && one.box == other.box && one.corner == other.corner && one.glow == other.glow
            && one.reveal == other.reveal && one.turn == other.turn && one.ripples == other.ripples
    }
}

/// The moments a finished picture comes through in, which the light, the hand and the client all keep.
public enum PortalLanding {
    /// When the picture breaks through, in seconds from the moment it is here.
    public static let impact = 0.3
    /// When the last of the picture has come through.
    public static let revealed = 1.05
    /// When the opening is gone and only the picture is left, exactly where the client draws it itself.
    public static let done = 1.25
}

/// The moments a render sets out in.
public enum PortalSummons {
    /// When the opening, drawn in like a breath, springs open.
    public static let burst = 0.24
}
