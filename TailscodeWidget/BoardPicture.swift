import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif

/// A board's rows, all of them drawn in one picture.
///
/// The system keeps a card for every state it may show and lays each of its views out from nothing
/// to do it, so what a card costs the phone is how many views and texts it is made of, not what
/// they look like. Everything about a row that stands still between two updates (its plate, orb,
/// name, line and pulse, and a clock that has stopped) is therefore one `Canvas`, and only a clock
/// that runs is a view, because only the system can move it. Over them each row has one clear link
/// that opens its chat and says the row to VoiceOver; the picture and the clocks say nothing.
struct BoardRows: View {
    let rows: [(id: String, model: CardModel)]
    let style: BoardRowStyle

    @Environment(\.isLuminanceReduced) private var reduced

    var body: some View {
        let ends = rows.map { BoardEnd($0.model, clockSize: style.clockSize) }
        PlacedLayout(height: style.height(rows.count), places: { [style] width in
            style.spots(ends: ends, width: width).map { .init(frame: $0.area) }
        }) {
            ForEach(rows, id: \.id) { touch($0.id, $0.model) }
        }
        .background { drawn(ends) }
    }

    private func drawn(_ ends: [BoardEnd]) -> some View {
        let running = rows.indices.filter { rows[$0].model.state.endedAt == nil }
        return PlacedLayout(height: style.height(rows.count), places: { [style] width in
            let whole = CGRect(x: 0, y: 0, width: width, height: style.height(ends.count))
            let spots = style.spots(ends: ends, width: width)
            return [.init(frame: whole.insetBy(dx: -MarkPen.bleed, dy: -MarkPen.bleed))]
                + running.map { .init(frame: spots[$0].clock) }
        }) {
            Canvas { context, size in
                context.translateBy(x: MarkPen.bleed, y: MarkPen.bleed)
                let spots = style.spots(ends: ends, width: size.width - MarkPen.bleed * 2)
                for (row, spot) in zip(rows, spots) {
                    BoardPen(model: row.model, style: style, reduced: reduced).draw(spot, in: context)
                }
            }
            ForEach(running, id: \.self) { index in
                let model = rows[index].model
                RunningClock(
                    start: model.state.startedAt, size: style.clockSize, ink: model.inks.text.opacity(0.85),
                    alone: model.isQuiet)
            }
        }
        .accessibilityRepresentation { EmptyView() }
    }

    @ViewBuilder private func touch(_ id: String, _ model: CardModel) -> some View {
        if style.opensChats, let url = BoardModel.url(id) {
            Link(destination: url) { Color.clear.contentShape(Rectangle()) }
                .accessibilityLabel(Text(verbatim: model.accessibilitySummary))
        } else {
            Color.clear.spoken(model.accessibilitySummary)
        }
    }
}

/// What stands at the end of one row, and how wide: its clock, and its last minute's pulse while it
/// works.
struct BoardEnd: Sendable {
    let clock: CGFloat
    let pulse: CGFloat?
}

extension BoardEnd {
    init(_ model: CardModel, clockSize: CGFloat) {
        self.init(
            clock: RunningClock.width(
                ran: (model.state.endedAt ?? Date()).timeIntervalSince(model.state.startedAt), size: clockSize,
                alone: model.isQuiet),
            pulse: model.pulse.map { CardBeat.width($0.count) })
    }
}

/// Where the parts of one row stand.
struct BoardSpot {
    let area: CGRect
    let mark: CGRect
    let title: CGRect
    var line: CGRect?
    let clock: CGRect
    var beat: CGRect?
}

/// The ways a board lays its rows out.
enum BoardRowStyle: Sendable {
    /// Two or three rows on the Lock Screen: the pulse under the clock.
    case list
    /// Four to six on the Lock Screen: the wall's tiles, two to a line.
    case tiles
    /// Under the expanded island: the name and its line side by side.
    case island
    /// On Apple Watch and in CarPlay: the name and the clock.
    case small

    private var rowHeight: CGFloat {
        switch self {
        case .list: 28
        case .tiles: 30
        case .island: 18
        case .small: 16
        }
    }

    private var gap: CGFloat {
        switch self {
        case .list: 6
        case .tiles, .island: 5
        case .small: 4
        }
    }

    var titleSize: CGFloat {
        switch self {
        case .list: 12
        case .tiles, .island: 11
        case .small: 10
        }
    }

    var lineSize: CGFloat { self == .tiles ? 9 : 10 }
    var clockSize: CGFloat { self == .list ? 12 : 11 }
    var opensChats: Bool { self != .small }
    private var columns: Int { self == .tiles ? 2 : 1 }

    func height(_ count: Int) -> CGFloat {
        let lines = CGFloat((count + columns - 1) / columns)
        return max(0, lines * (rowHeight + gap) - gap)
    }

    /// Where each row's parts stand in a board `width` wide, given what stands at each row's end. The
    /// island's lines stand under one another, so they all leave the room its widest clock needs.
    func spots(ends: [BoardEnd], width: CGFloat) -> [BoardSpot] {
        let across = (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let widest = ends.map(\.clock).max() ?? 0
        return ends.enumerated().map { index, end in
            spot(
                CGRect(
                    x: CGFloat(index % columns) * (across + gap), y: CGFloat(index / columns) * (rowHeight + gap),
                    width: across, height: rowHeight),
                end: end, widest: widest)
        }
    }

    private func spot(_ area: CGRect, end: BoardEnd, widest: CGFloat) -> BoardSpot {
        func at(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: area.minX + x, y: area.minY + y, width: max(0, width), height: height)
        }
        let width = area.width, tall = area.height, clock = end.clock
        switch self {
        case .list:
            let words = tall + 10, pulse = end.pulse
            return BoardSpot(
                area: area, mark: at(0, 0, tall, tall), title: at(words, 0, width - words - clock - 6, 15),
                line: at(words, 15, width - words - (pulse ?? clock) - 6, 13),
                clock: at(width - clock, 0, clock, pulse == nil ? tall : 16),
                beat: pulse.map { at(width - $0, tall - 9, $0, 9) })
        case .tiles:
            let side: CGFloat = 7, orb: CGFloat = 22, words = side + orb + 7, last = width - side
            return BoardSpot(
                area: area, mark: at(side, 4, orb, orb), title: at(words, 3, last - words - clock - 4, 13),
                line: at(words, 16, last - words, 11), clock: at(last - clock, 3, clock, 13))
        case .island:
            let words = tall + 8, room = width - words - widest - 4, title = (room * 0.5).rounded()
            return BoardSpot(
                area: area, mark: at(0, 0, tall, tall), title: at(words, 0, title, tall),
                line: at(words + title + 8, 0, room - title - 8, tall), clock: at(width - clock, 0, clock, tall))
        case .small:
            let words = tall + 6
            return BoardSpot(
                area: area, mark: at(0, 0, tall, tall), title: at(words, 0, width - words - clock - 2, tall),
                clock: at(width - clock, 0, clock, tall))
        }
    }
}

/// Draws the still parts of one row of a board.
struct BoardPen {
    let model: CardModel
    let style: BoardRowStyle
    let marks: MarkPen

    private static let corner: CGFloat = 10

    init(model: CardModel, style: BoardRowStyle, reduced: Bool) {
        self.model = model
        self.style = style
        marks = MarkPen(model: model, reduced: reduced)
    }

    func draw(_ spot: BoardSpot, in context: GraphicsContext) {
        if style == .tiles { plate(spot.area, in: context) }
        if style == .island { marks.dot(spot.mark, in: context) } else { marks.orb(spot.mark, in: context) }
        write(model.title, size: style.titleSize, weight: .semibold, ink: model.inks.text, at: spot.title, in: context)
        if let line = spot.line {
            write(model.headline, size: style.lineSize, weight: .medium, ink: model.ink, at: line, in: context)
        }
        if let endedAt = model.state.endedAt { stopped(endedAt, at: spot.clock, in: context) }
        if let beat = spot.beat, let beats = model.pulse { CardBeat.draw(beats, ink: model.ink, at: beat, in: context) }
    }

    /// The wall's faint plate with the row's ink at its edge, or the rainbow of ultracode.
    private func plate(_ area: CGRect, in context: GraphicsContext) {
        func edge(_ width: CGFloat) -> Path {
            Path(
                roundedRect: area.insetBy(dx: width / 2, dy: width / 2), cornerRadius: Self.corner - width / 2,
                style: .continuous)
        }
        context.fill(
            Path(roundedRect: area, cornerRadius: Self.corner, style: .continuous),
            with: .color(model.inks.text.opacity(0.06)))
        if model.ultra {
            context.stroke(edge(1.5), with: marks.rainbow(around: area, opacity: 0.85), lineWidth: 1.5)
        } else {
            context.stroke(edge(0.75), with: .color(model.ink.opacity(0.28)), lineWidth: 0.75)
        }
    }

    /// One line of words from the leading edge of its place, cut where the place ends.
    private func write(
        _ words: String, size: CGFloat, weight: Font.Weight, ink: Color, at place: CGRect, in context: GraphicsContext
    ) {
        let text = context.resolve(
            Text(verbatim: words).font(.system(size: size, weight: weight)).foregroundStyle(ink))
        let tall = text.measure(in: CGSize(width: place.width, height: size * 1.5)).height
        context.draw(text, in: CGRect(x: place.minX, y: place.midY - tall / 2, width: place.width, height: tall))
    }

    private func stopped(_ endedAt: Date, at place: CGRect, in context: GraphicsContext) {
        context.draw(
            Text(verbatim: RunningClock.stopped(from: model.state.startedAt, to: endedAt))
                .font(.system(size: style.clockSize, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(model.ink),
            at: CGPoint(x: place.maxX, y: place.midY), anchor: .trailing)
    }
}
