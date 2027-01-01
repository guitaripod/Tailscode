import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif

/// Draws a card's marks into a picture: the wall's orb and the island's dot.
///
/// Both are a handful of shapes and gradients, and a card wears up to a dozen of them. As views each
/// shape was laid out, resolved and written out again for every state the system keeps of the card;
/// drawn here they cost nothing that can be measured.
struct MarkPen {
    let model: CardModel
    /// Whether the screen is dimmed, where nothing glows.
    let reduced: Bool

    /// How far outside its own place a mark may draw: the rainbow of ultracode stands just past the
    /// ring.
    static let bleed: CGFloat = 3

    /// The wall's orb: the context ring, a lit core for work, the amber hand for a turn stopped for
    /// the person, a ring with one dot for work the machine still carries, a flat line for a card
    /// that has heard nothing, and a check, a cross, a square or a question for an ending.
    func orb(_ area: CGRect, in canvas: GraphicsContext) {
        let context = dimmed(canvas)
        let size = area.width, ring = max(1.5, size * 0.07), ink = model.ink, mark = model.look.mark
        func round(_ inset: CGFloat) -> Path { Path(ellipseIn: area.insetBy(dx: inset, dy: inset)) }
        if model.ultra {
            context.stroke(round(-size * 0.06), with: rainbow(around: area), lineWidth: max(1.2, size * 0.05))
        }
        context.stroke(round(ring / 2), with: .color(ink.opacity(0.18)), lineWidth: ring)
        if mark == .orb || mark == .quiet || mark == .ask { filled(area, ring: ring, in: context) }
        switch mark {
        case .orb: core(area, scale: model.look.state == .thinking ? 0.5 : 0.56, in: context)
        case .ask:
            context.fill(round(size * 0.16), with: .color(ink.opacity(0.22)))
            symbol(model.look.symbol, size: size * 0.36, weight: .bold, ink: ink, in: area, context)
        case .background:
            context.stroke(round(size * 0.2), with: .color(ink.opacity(0.85)), lineWidth: ring)
            carried(area, in: context)
        case .quiet:
            let wide = size * 0.42, tall = max(2, size * 0.07)
            let bar = CGRect(x: area.midX - wide / 2, y: area.midY - tall / 2, width: wide, height: tall)
            context.fill(Path(roundedRect: bar, cornerRadius: tall / 2), with: .color(ink))
        case .check, .cross, .stop, .unknown:
            context.fill(round(ring), with: .color(ink.opacity(0.16)))
            symbol(Self.symbol(mark), size: size * 0.4, weight: .heavy, ink: ink, in: area, context)
        }
    }

    /// The island's dot: lit in the state's ink, wearing the face's symbol while the turn runs and
    /// the ending's mark once it ends.
    func dot(_ area: CGRect, in canvas: GraphicsContext) {
        let context = dimmed(canvas)
        let size = area.width, ink = model.ink
        context.fill(
            Path(ellipseIn: area),
            with: .radialGradient(
                Gradient(colors: [ink.opacity(0.95), ink.opacity(0.55)]),
                center: CGPoint(x: area.minX + size * 0.35, y: area.minY + size * 0.3), startRadius: 0,
                endRadius: size * 0.7))
        if model.ultra { context.stroke(Path(ellipseIn: area), with: rainbow(around: area), lineWidth: 1.5) }
        symbol(Self.worn(model.look), size: size * 0.46, weight: .bold, ink: model.inks.deep, in: area, context)
    }

    /// The symbol the island's dot wears.
    static func worn(_ look: LiveActivityLook) -> String {
        switch look.mark {
        case .check, .cross, .stop, .unknown: return symbol(look.mark)
        case .quiet: return "minus"
        case .orb, .ask, .background: return look.symbol
        }
    }

    /// Ultracode's colours around a place, turned to where the model's phase has them.
    func rainbow(around area: CGRect, opacity: Double = 1) -> GraphicsContext.Shading {
        .conicGradient(
            Gradient(
                colors: Ultracode.rainbowStops.map {
                    Color(red: $0.red, green: $0.green, blue: $0.blue).opacity(opacity)
                }),
            center: CGPoint(x: area.midX, y: area.midY), angle: .radians(model.phase * 2))
    }

    private func dimmed(_ context: GraphicsContext) -> GraphicsContext {
        var context = context
        if model.unheard { context.opacity = 0.45 }
        return context
    }

    /// How full the context is, around the ring. Past 85 % it turns amber, the wall's sign that a
    /// compaction is near.
    private func filled(_ area: CGRect, ring: CGFloat, in context: GraphicsContext) {
        guard model.isLive, let fill = model.brief?.fill else { return }
        let share = min(max(fill, 0), 1)
        var arc = Path()
        arc.addArc(
            center: CGPoint(x: area.midX, y: area.midY), radius: (area.width - ring) / 2,
            startAngle: .degrees(-90), endAngle: .degrees(360 * share - 90), clockwise: false)
        context.stroke(
            arc, with: .color(share > 0.85 ? model.inks.needs : model.ink),
            style: StrokeStyle(lineWidth: ring, lineCap: .round))
    }

    /// The lit core. Its glow is a gradient of its own and not a shadow, which is a blur the Lock
    /// Screen would run again each time it draws the card.
    private func core(_ area: CGRect, scale: CGFloat, in context: GraphicsContext) {
        let size = area.width, radius = size * scale / 2, ink = model.ink
        let centre = CGPoint(x: area.midX, y: area.midY)
        func disc(_ radius: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
        }
        if !reduced {
            let reach = radius + size * 0.24
            context.fill(
                disc(reach),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: ink.opacity(0.5), location: radius / reach),
                        .init(color: ink.opacity(0.16), location: (radius + size * 0.1) / reach),
                        .init(color: ink.opacity(0), location: 1),
                    ]), center: centre, startRadius: 0, endRadius: reach))
        }
        context.fill(
            disc(radius),
            with: .radialGradient(
                Gradient(colors: [.white.opacity(0.95), ink, ink.opacity(0.35)]),
                center: CGPoint(x: centre.x - radius * 0.24, y: centre.y - radius * 0.32), startRadius: 0,
                endRadius: radius * 1.24))
    }

    /// The one dot of work the machine still carries, as far around as the phase has taken it.
    private func carried(_ area: CGRect, in context: GraphicsContext) {
        let turn = model.phase * 2, reach = area.width * 0.3, size = area.width * 0.16
        let at = CGPoint(x: area.midX + sin(turn) * reach, y: area.midY - cos(turn) * reach)
        context.fill(
            Path(ellipseIn: CGRect(x: at.x - size / 2, y: at.y - size / 2, width: size, height: size)),
            with: .color(model.ink))
    }

    private func symbol(
        _ name: String, size: CGFloat, weight: Font.Weight, ink: Color, in area: CGRect, _ context: GraphicsContext
    ) {
        context.draw(
            Text(Image(systemName: name)).font(.system(size: size, weight: weight)).foregroundStyle(ink),
            at: CGPoint(x: area.midX, y: area.midY))
    }

    private static func symbol(_ mark: LiveActivityLook.Mark) -> String {
        switch mark {
        case .check: return "checkmark"
        case .cross: return "xmark"
        case .stop: return "stop.fill"
        case .unknown: return "questionmark"
        case .orb, .ask, .background, .quiet: return "circle.fill"
        }
    }
}

/// One mark standing by itself, in a picture of its own that fades to the next when `shown`, what
/// the mark is, changes.
private struct MarkPicture<Shown: Hashable>: View {
    let model: CardModel
    let size: CGFloat
    let shown: Shown
    let draw: (MarkPen) -> (CGRect, GraphicsContext) -> Void

    @Environment(\.isLuminanceReduced) private var reduced

    var body: some View {
        Canvas { context, whole in
            draw(MarkPen(model: model, reduced: reduced))(
                CGRect(origin: .zero, size: whole).insetBy(dx: MarkPen.bleed, dy: MarkPen.bleed), context)
        }
        .id(shown)
        .transition(.opacity)
        .animation(CardMotion.spring(reduced), value: shown)
        .padding(-MarkPen.bleed)
        .frame(width: size, height: size)
        .accessibilityElement()
    }
}

/// The wall's orb for one card.
struct CardOrb: View {
    let model: CardModel
    let size: CGFloat

    var body: some View {
        MarkPicture(model: model, size: size, shown: model.look.mark) { $0.orb }
            .accessibilityLabel(model.look.word)
    }
}

/// The compact island's leading mark and the minimal one.
struct IslandDot: View {
    let model: CardModel
    let size: CGFloat

    var body: some View {
        MarkPicture(model: model, size: size, shown: MarkPen.worn(model.look)) { $0.dot }
            .accessibilityLabel("\(model.look.word), \(model.state.line)")
    }
}
