import Foundation
import Synchronization

/// Which colours the usage meters walk as a window fills. ``hetero`` is the original spectrum
/// round the hue wheel; every other theme follows one of Tailscode's own themes, walking that
/// theme's signals from its accent through its identity colours to its warning and danger at the
/// wall, read against the theme's dark or light face and corrected to the surface it sits on.
public struct UsageMeterTheme: Sendable, Hashable, Codable {
    public let id: String
    public let name: String
    public let blurb: String
    /// The Tailscode theme this meter follows, or nil for the spectrum walk.
    public let appThemeID: String?

    public static let hetero = UsageMeterTheme(
        id: "hetero", name: "Hetero",
        blurb: Localized.text("The spectrum walk — violet at empty through to magenta at the wall"),
        appThemeID: nil)

    public static let all: [UsageMeterTheme] = [.hetero] + AppTheme.all.map { theme in
        UsageMeterTheme(
            id: theme.id, name: theme.name, blurb: theme.blurb, appThemeID: theme.id)
    }

    public static let fallback = UsageMeterTheme.hetero

    public static func named(_ id: String?) -> UsageMeterTheme {
        guard let id, let theme = all.first(where: { $0.id == id }) else { return fallback }
        return theme
    }

    public init(id: String, name: String, blurb: String, appThemeID: String?) {
        self.id = id
        self.name = name
        self.blurb = blurb
        self.appThemeID = appThemeID
    }

    public init(from decoder: Decoder) throws {
        let id = try decoder.singleValueContainer().decode(String.self)
        self = Self.named(id)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}

/// The colour a usage bar wears at every point along it: one vivid walk round the whole hue wheel,
/// violet where nothing is spent, through azure, cyan, spring green, lime, yellow, amber and
/// orange, to red and a hot magenta at the wall — or, for a theme-following ``UsageMeterTheme``,
/// that theme's own walk from its accent to its danger. A bar is painted with the walk from its
/// empty end up to its fill, so how far round the walk the head has come is how much is gone, and
/// every client draws the same colour at the same fraction.
///
/// The anchors are authored for a dark ground at full chroma, where every one already reads as a
/// graphical mark (3:1). On a light ground each sample is moved in OKLab lightness only until it
/// clears ``lightFloor``: a bar is a shape on a tinted track, not a line of text, and holding a
/// yellow to 3:1 on white turns it olive, so the floor is set where the walk stays vivid and
/// still separates cleanly from the ground.
public struct UsageSpectrum: Sendable, Equatable {
    public struct Stop: Sendable, Equatable {
        public let position: Double
        public let hex: String
        public let rgb: PresenceRGB
    }

    /// The authored walk, as fractions of the bar. The floors the rest of the app reads pressure
    /// at (``QuotaSurface/Pressure``) land on yellow and red, so the hue says the same thing the
    /// words do.
    public static let anchors: [(position: Double, hex: String)] = [
        (0.00, "#7a5cff"),
        (0.10, "#3f7fff"),
        (0.20, "#00b8ff"),
        (0.30, "#00e0e0"),
        (0.40, "#00f08a"),
        (0.50, "#8af23a"),
        (0.60, "#f5e800"),
        (0.70, "#ffb000"),
        (0.78, "#ff7a1a"),
        (0.85, "#ff3d3d"),
        (0.93, "#ff2d78"),
        (1.00, "#ff22c4"),
    ]

    /// How finely the walk is sampled. Neighbouring samples sit close enough in OKLab that a
    /// toolkit's own linear interpolation between them never visibly leaves the curve.
    public static let resolution = 48

    /// The contrast every sample holds on a light ground.
    public static let lightFloor = 1.8

    /// The share of each sample's chroma a calm walk keeps. Lightness and hue stay, so the walk
    /// still runs violet to magenta and the contrast floors still hold; only the glare goes.
    public static let calmChroma = 0.3

    /// The share of a bar's halo a calm walk keeps: a coloured glow is most of what makes a
    /// usage surface look loud, so it is turned down with the walk.
    public static let calmHalo = 0.4

    public let canvas: String
    public let isDark: Bool
    public let calm: Bool
    public let theme: UsageMeterTheme
    public let stops: [Stop]

    /// The walk as it reads on `canvas`, muted when `calm` is set. Built once per canvas, per
    /// register and per theme and remembered: there are a handful of grounds and every bar on a
    /// busy list asks.
    public init(canvas: String, calm: Bool = false, theme: UsageMeterTheme = .hetero) {
        self = Self.memo(canvas, calm: calm, theme: theme)
    }

    /// How much of a bar's halo this walk keeps, as a share of the state's own glow.
    public var haloScale: Double { calm ? Self.calmHalo : 1 }

    private init(building canvas: String, calm: Bool, theme: UsageMeterTheme) {
        self.canvas = canvas
        self.calm = calm
        self.theme = theme
        let isDark = (Contrast.luminance(canvas) ?? 0) < 0.18
        self.isDark = isDark
        let floor = isDark ? Contrast.secondary : Self.lightFloor
        let walk = Self.anchors(themeID: theme.appThemeID, dark: isDark)
        stops = (0...Self.resolution).map { index in
            let position = Double(index) / Double(Self.resolution)
            let authored = Self.authored(at: position, in: walk)
            let raw =
                calm ? Contrast.muted(authored, chroma: Self.calmChroma) ?? authored : authored
            let hex = Contrast.adjusted(raw, on: canvas, ratio: floor) ?? raw
            return Stop(
                position: position, hex: hex,
                rgb: PresenceRGB(hex: hex) ?? PresenceRGB(red: 0.5, green: 0.5, blue: 0.5))
        }
    }

    /// The colour at `fraction` of the bar.
    public func color(at fraction: Double) -> PresenceRGB {
        let clamped = min(max(fraction.isFinite ? fraction : 0, 0), 1)
        let scaled = clamped * Double(Self.resolution)
        let lower = min(Int(scaled), Self.resolution - 1)
        let amount = scaled - Double(lower)
        let start = stops[lower].rgb
        let end = stops[lower + 1].rgb
        if amount <= 0.000_001 { return start }
        if amount >= 0.999_999 { return end }
        let mixed = Contrast.blendChannels(
            (start.red, start.green, start.blue), (end.red, end.green, end.blue), amount)
        return PresenceRGB(red: mixed.red, green: mixed.green, blue: mixed.blue)
    }

    public func hex(at fraction: Double) -> String {
        let rgb = color(at: fraction)
        return Contrast.hex(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    /// The walk closed into a loop, for a ring with no head: a spent window's full circle. The
    /// walk is laid over the first `close` of the turn and the rest blends from magenta back to
    /// violet in OKLab, so twelve o'clock is a gradient like every other angle instead of the hard
    /// seam where the walk's two ends meet.
    public func loop(closingFrom close: Double = 0.9, steps: Int = 10) -> [Stop] {
        let close = min(max(close, 0.5), 0.99)
        let walked = stops.map { Stop(position: $0.position * close, hex: $0.hex, rgb: $0.rgb) }
        guard let first = stops.first, let last = stops.last, steps > 0 else { return walked }
        let closing = (1...steps).map { step -> Stop in
            let amount = Double(step) / Double(steps)
            let position = close + (1 - close) * amount
            guard step < steps else { return Stop(position: 1, hex: first.hex, rgb: first.rgb) }
            let mixed = Contrast.blendChannels(
                (last.rgb.red, last.rgb.green, last.rgb.blue),
                (first.rgb.red, first.rgb.green, first.rgb.blue), amount)
            let rgb = PresenceRGB(red: mixed.red, green: mixed.green, blue: mixed.blue)
            return Stop(
                position: position,
                hex: Contrast.hex(red: rgb.red, green: rgb.green, blue: rgb.blue), rgb: rgb)
        }
        return walked + closing
    }

    /// The walk from `start` to `end` of the bar, as stops re-measured against that span alone:
    /// what a gradient drawn across just the fill, or just the tail, should be given. The span's
    /// own ends are always stops, so the gradient begins and lands on the exact colours.
    public func stops(from start: Double, to end: Double) -> [Stop] {
        let low = min(max(start, 0), 1)
        let high = min(max(end, low), 1)
        let width = high - low
        guard width > 0.000_1 else {
            let only = color(at: low)
            let hex = Contrast.hex(red: only.red, green: only.green, blue: only.blue)
            return [
                Stop(position: 0, hex: hex, rgb: only), Stop(position: 1, hex: hex, rgb: only),
            ]
        }
        func stop(at fraction: Double) -> Stop {
            let rgb = color(at: fraction)
            return Stop(
                position: (fraction - low) / width,
                hex: Contrast.hex(red: rgb.red, green: rgb.green, blue: rgb.blue), rgb: rgb)
        }
        let inside = stops.filter { $0.position > low && $0.position < high }
            .map { Stop(position: ($0.position - low) / width, hex: $0.hex, rgb: $0.rgb) }
        return [stop(at: low)] + inside + [stop(at: high)]
    }

    private static func anchors(themeID: String?, dark: Bool)
        -> [(position: Double, hex: String)]
    {
        guard let themeID else { return Self.anchors }
        let palette = AppTheme.named(themeID).palette(dark: dark).corrected()
        return [
            (0.00, palette.accentDim),
            (0.15, palette.accent),
            (0.35, palette.info),
            (0.50, palette.special),
            (0.60, palette.warn),
            (0.85, palette.danger),
            (1.00, palette.danger),
        ]
    }

    /// The authored walk at `position`, mixed in OKLab between the two anchors around it.
    private static func authored(at position: Double, in anchors: [(position: Double, hex: String)])
        -> String
    {
        guard let upper = anchors.firstIndex(where: { $0.position >= position }), upper > 0 else {
            return anchors[0].hex
        }
        let below = anchors[upper - 1]
        let above = anchors[upper]
        let amount = (position - below.position) / (above.position - below.position)
        return Contrast.blend(below.hex, above.hex, amount) ?? above.hex
    }

    private static let cache = Mutex<[String: UsageSpectrum]>([:])

    private static func memo(_ canvas: String, calm: Bool, theme: UsageMeterTheme)
        -> UsageSpectrum
    {
        let key = "\(canvas.lowercased())|\(calm)|\(theme.id)"
        if let known = cache.withLock({ $0[key] }) { return known }
        let built = UsageSpectrum(building: canvas.lowercased(), calm: calm, theme: theme)
        cache.withLock { $0[key] = built }
        return built
    }
}

/// How a usage bar dresses for the state it is in, on top of the spectrum's colour: how strongly
/// its head glows, how loudly its projected tail is striped, how much of the head's colour washes
/// into the empty track, and whether a spent window breathes. Toolkit-free, so the three clients
/// cannot disagree about what "nearly out" looks like.
public struct UsageBarStyle: Sendable, Equatable {
    public enum State: Sendable, Equatable, CaseIterable {
        /// Little spent and nothing heading anywhere.
        case calm
        /// A real share spent, still nothing to worry about.
        case building
        /// Past the tight floor, or a pace that will make it tight.
        case tight
        /// Nearly out, or a pace that runs out before the reset.
        case critical
        /// Used up.
        case wall
    }

    public static let buildingFloor = 0.3

    public let state: State
    /// Opacity of the halo behind the fill's head, before the canvas scales it.
    public let glow: Double
    /// Opacity of the projected tail's stripes.
    public let tailAlpha: Double
    /// How much of the head's colour the empty track carries.
    public let trackTint: Double
    /// A spent window's halo rises and falls; nothing else on a usage surface moves.
    public let breathes: Bool
    /// Opacity of the light along the top of the fill that gives it its depth.
    public let gloss: Double

    public init(fill: Double, tone: ContextFill.Tone, tailTone: ContextFill.Tone = .quiet) {
        let state = Self.state(fill: fill, tone: tone, tailTone: tailTone)
        self.state = state
        switch state {
        case .calm: glow = 0.35
        case .building: glow = 0.5
        case .tight: glow = 0.65
        case .critical: glow = 0.85
        case .wall: glow = 1
        }
        switch tailTone {
        case .quiet: tailAlpha = 0.5
        case .attention: tailAlpha = 0.75
        case .danger: tailAlpha = 0.95
        }
        trackTint = state == .wall ? 0.26 : state == .critical ? 0.2 : 0.14
        breathes = state == .wall
        gloss = 0.28
    }

    /// The bar's state from its level, raised by what its pace says: a half-spent window running
    /// out before the reset is critical even though its level alone is only building.
    public static func state(fill: Double, tone: ContextFill.Tone, tailTone: ContextFill.Tone)
        -> State
    {
        let level: State
        switch QuotaSurface.Pressure(fraction: fill) {
        case .usedUp: return .wall
        case .nearlyOut: level = .critical
        case .gettingTight: level = .tight
        case .roomToSpare: level = fill >= buildingFloor ? .building : .calm
        }
        let paced: State
        switch (tone, tailTone) {
        case (.danger, _), (_, .danger): paced = .critical
        case (.attention, _), (_, .attention): paced = .tight
        default: paced = .calm
        }
        return rank(paced) > rank(level) ? paced : level
    }

    /// The halo's opacity on a ground: a light canvas takes a softer halo, since a coloured glow on
    /// white reads as a smudge long before it reads as light.
    public func glow(isDark: Bool) -> Double {
        isDark ? glow : glow * 0.55
    }

    private static func rank(_ state: State) -> Int {
        State.allCases.firstIndex(of: state) ?? 0
    }
}
