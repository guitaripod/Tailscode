import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif

/// The Colosseum's colours for a card: the theme the app is wearing, read from the shared
/// container because an extension cannot see the app's own defaults, always on its dark side —
/// the Colosseum's rule, since a card is a screen-within-a-screen and reads as one only when it is dark.
struct CardInks {
    let palette: WallPalette

    static var current: CardInks {
        let stored = ThemeSelection.mirrored(suiteName: UsageWidgetStore.suiteName)
        return CardInks(palette: WallPalette.current(theme: AppTheme.named(stored.themeID)))
    }

    func ink(_ look: LiveActivityLook) -> Color { Color(palette.ink(for: look.state)) }

    var ground: Color { Color(palette.ground) }
    var deep: Color { Color(palette.deep) }
    var text: Color { Color(palette.text) }
    var dim: Color { Color(palette.dim) }
    var rule: Color { Color(palette.rule) }
    var needs: Color { Color(palette.needs) }
    var failed: Color { Color(palette.failed) }
    var finished: Color { Color(palette.finished) }
    var working: Color { Color(palette.working) }
    var thinking: Color { Color(palette.thinking) }
}

extension Color {
    init(_ ink: WallInk) {
        self.init(.sRGB, red: ink.red, green: ink.green, blue: ink.blue, opacity: 1)
    }
}

/// How long a change on a card takes to arrive. The platform cuts every animation on a Live
/// Activity at two seconds and runs none on an Always-On screen, so each gesture is shorter than
/// that and the caller passes the luminance it was given.
enum CardMotion {
    static func spring(_ reduced: Bool) -> Animation? {
        reduced ? nil : .spring(duration: 0.7, bounce: 0.18)
    }

    static func drift(_ reduced: Bool) -> Animation? {
        reduced ? nil : .easeInOut(duration: 1.8)
    }
}

/// The wall's ground under a Lock Screen card: the theme's deep colour, a glow of the state's ink
/// where the orb sits, a faint grid, and a few motes. Each update moves the glow a little along its
/// path, so a turn that keeps sending news drifts the way the wall does, and a settled card, which
/// hears nothing, holds perfectly still. The motes stand where the chat's own seed puts them, in
/// the grid's picture: a view for each was sixteen more to lay out for every state the system keeps.
struct CardGround: View {
    let inks: CardInks
    let ink: Color
    let phase: Double
    let seed: UInt64
    let live: Bool

    @Environment(\.isLuminanceReduced) private var reduced

    var body: some View {
        ZStack {
            LinearGradient(colors: [inks.ground, inks.deep], startPoint: .top, endPoint: .bottom)
            mesh
            Canvas { context, size in
                guard size.width.isFinite, size.height.isFinite else { return }
                grid(context, size)
                if !reduced { motes(context, size) }
            }
        }
        .accessibilityHidden(true)
    }

    private var glow: Double { live ? 0.32 : 0.2 }

    private var mesh: some View {
        let sway = Float(sin(phase) * 0.06)
        let lift = Float(cos(phase * 0.7) * 0.05)
        return MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.5 + sway, 0], [1, 0],
                [0, 0.5 + lift], [0.42 + sway, 0.55 - lift], [1, 0.5 - lift],
                [0, 1], [0.5 - sway, 1], [1, 1],
            ],
            colors: [
                ink.opacity(glow), ink.opacity(glow * 0.35), inks.deep.opacity(0),
                ink.opacity(glow * 0.45), inks.thinking.opacity(0.06), inks.deep.opacity(0),
                inks.deep.opacity(0), inks.working.opacity(0.05), ink.opacity(glow * 0.18),
            ]
        )
        .animation(CardMotion.drift(reduced), value: phase)
    }

    private func grid(_ context: GraphicsContext, _ size: CGSize) {
        let step: CGFloat = 18
        var path = Path()
        var x: CGFloat = step
        while x < size.width {
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: size.height))
            x += step
        }
        var y: CGFloat = step
        while y < size.height {
            path.move(to: CGPoint(x: 0, y: y))
            path.addLine(to: CGPoint(x: size.width, y: y))
            y += step
        }
        context.stroke(path, with: .color(inks.text.opacity(0.035)), lineWidth: 0.5)
    }

    /// A few points of light, fading out towards the card's sides.
    private func motes(_ context: GraphicsContext, _ size: CGSize) {
        for mote in Self.motes(seed: seed) {
            let place = CGRect(
                x: mote.x * size.width - mote.radius, y: mote.y * size.height - mote.radius,
                width: mote.radius * 2, height: mote.radius * 2)
            context.fill(Path(ellipseIn: place), with: .color(ink.opacity(mote.alpha * Self.edgeFade(mote.x))))
        }
    }

    static func edgeFade(_ x: Double) -> Double {
        min(1, max(0, x) * 8, max(0, 1 - x) * 8)
    }

    struct Mote {
        let x: Double
        let y: Double
        let radius: CGFloat
        let alpha: Double
    }

    static func motes(seed: UInt64) -> [Mote] {
        var generator = SplitMix(seed: seed)
        return (0..<16).map { _ in
            Mote(
                x: generator.unit(), y: generator.unit(), radius: 0.6 + generator.unit() * 1.1,
                alpha: 0.12 + generator.unit() * 0.28)
        }
    }
}

/// A seeded generator, so a card's motes sit in the same places on every redraw.
struct SplitMix {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

/// The last minute of the agent's pulse as the wall draws it under a tile: one bar per slice,
/// oldest on the left, flat where nothing arrived. One picture, because a view for each bar was two
/// dozen of them on every card.
struct CardBeat: View {
    let beats: [Int]
    let ink: Color
    let height: CGFloat

    nonisolated private static let bar: CGFloat = 2, step: CGFloat = 3.5

    /// How wide `count` bars stand.
    nonisolated static func width(_ count: Int) -> CGFloat { CGFloat(count) * step - (step - bar) }

    var body: some View {
        Canvas { context, size in
            Self.draw(beats, ink: ink, at: CGRect(origin: .zero, size: size), in: context)
        }
        .frame(width: Self.width(beats.count), height: height)
        .accessibilityHidden(true)
    }

    nonisolated static func draw(_ beats: [Int], ink: Color, at area: CGRect, in context: GraphicsContext) {
        for (index, beat) in beats.enumerated() {
            let share = Double(beat) / Double(AgentBeat.ceiling), tall = max(1.5, area.height * share)
            let place = CGRect(x: area.minX + CGFloat(index) * step, y: area.maxY - tall, width: bar, height: tall)
            context.fill(
                Path(roundedRect: place, cornerRadius: bar / 2),
                with: .color(ink.opacity(beat == 0 ? 0.22 : 0.45 + 0.55 * share)))
        }
    }
}

/// The thin rainbow a tile running at ultracode wears just inside its edge, turning a little with
/// every piece of news and still otherwise.
struct CardAura: View {
    let turn: Double
    let corner: CGFloat

    @Environment(\.isLuminanceReduced) private var reduced

    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .strokeBorder(
                AngularGradient(
                    colors: Ultracode.rainbowStops.map { Color(red: $0.red, green: $0.green, blue: $0.blue) },
                    center: .center, angle: .radians(turn)),
                lineWidth: 1.5
            )
            .opacity(0.85)
            .animation(CardMotion.drift(reduced), value: turn)
            .accessibilityHidden(true)
    }
}
