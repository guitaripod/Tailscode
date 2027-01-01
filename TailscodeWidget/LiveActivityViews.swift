import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import WidgetKit

extension ChatActivityAttributes.ContentState.Phase {
    /// The face an activity started by an older app process falls back to, spelled in the same
    /// vocabulary Core authors for these states.
    var fallback: LiveActivityFace {
        switch self {
        case .thinking: return LiveActivityFace(symbol: "brain", tone: .live)
        case .tool: return LiveActivityFace(symbol: "wrench.and.screwdriver", tone: .live)
        case .responding: return LiveActivityFace(symbol: "text.alignleft", tone: .live)
        case .approval: return LiveActivityFace(symbol: "hand.raised", tone: .attention)
        case .done: return LiveActivityFace(symbol: "checkmark.circle", tone: .live)
        case .error: return LiveActivityFace(symbol: "exclamationmark.triangle", tone: .danger)
        }
    }
}

extension ChatActivityAttributes.ContentState {
    /// Which thing the card is saying, when its sender named it — which every sender now does,
    /// the server included, so a push arriving while the phone slept reads in this phone's
    /// language rather than the server's.
    var reading: LiveActivityDetail? { detail.flatMap(LiveActivityDetail.init(rawValue:)) }

    /// The one short line a screen reader and the smallest presentations say.
    var line: String {
        guard let reading else { return statusText }
        return reading.line(
            tool: isSettled ? nil : lastTool, toolCount: toolCount, background: background ?? 0)
    }

    /// Stopped for the person — a live approval or a question the turn ended on. The island says
    /// so with the face rather than a clock, because a clock would read as work.
    var isWaitingOnYou: Bool { phase == .approval }
}

/// One card read once for every presentation that draws it: its face, its colours and its words.
/// Built from what the card shows rather than from the system's context so the in-app preview and
/// the Lock Screen draw the very same card.
struct CardModel {
    let state: ChatActivityAttributes.ContentState
    let title: String
    let server: String
    let inks: CardInks
    let look: LiveActivityLook
    let headline: String
    /// When the card was last seen to move, once it has been still long enough to say so.
    let quietSince: Date?
    /// A live card the platform called stale with no moment to count from: the old "waiting for
    /// updates" card a server from before the brief leaves.
    let unheard: Bool
    let seed: UInt64
    /// The turn in short as the person's own model told it, when it is of the turn on the card.
    let telling: LiveActivityTelling?

    init(
        state: ChatActivityAttributes.ContentState, title: String, server: String, isStale: Bool,
        seedKey: String, telling: LiveActivityTelling? = nil, inks: CardInks = .current
    ) {
        self.state = state
        self.telling = telling.flatMap { $0.belongs(toTurnStartedAt: state.startedAt) ? $0 : nil }
        self.title = state.title ?? title
        self.server = server
        self.inks = inks
        let live = !state.isSettled
        let moved = state.brief?.moved
        quietSince = live && isStale && !state.isWaitingOnYou ? moved : nil
        unheard = live && isStale && !state.isWaitingOnYou && moved == nil
        look = LiveActivityLook.read(
            detail: state.reading, settled: state.isSettled, background: state.background ?? 0,
            tool: state.lastTool, quietSince: quietSince, fallback: state.phase.fallback)
        headline = LiveActivityHeadline.line(
            detail: state.reading, statusText: state.statusText, brief: state.brief,
            tool: state.lastTool, toolCount: state.toolCount, background: state.background ?? 0,
            settled: state.isSettled)
        seed = Self.fnv(seedKey)
    }

    var ink: Color { unheard ? inks.dim : inks.ink(look) }
    var brief: LiveActivityBrief? { state.brief }
    var ultra: Bool { brief?.ultra == true }
    var isLive: Bool { !state.isSettled }
    /// A live card nothing has been heard of for a while.
    var isQuiet: Bool { quietSince != nil || unheard }
    /// The last minute's beats while the turn works, flat once it has gone quiet.
    var pulse: [Int]? {
        guard isLive, !state.isWaitingOnYou, let beats = brief?.beats, !beats.isEmpty else { return nil }
        return quietSince == nil ? beats : beats.map { _ in 0 }
    }

    /// Where the ground and the aura stand: moved on by every update a live card receives and held
    /// where the turn left it once it settles, so a settled card never moves. Counted from the
    /// turn's start and set apart by the seed, because the angle of a gradient is kept in single
    /// precision: counted from the calendar's it was hundreds of millions of radians, where a whole
    /// turn is too small to be told from none, and the rainbow of ultracode came out one flat red.
    var phase: Double {
        let anchor = state.endedAt ?? brief?.moved ?? state.startedAt
        return max(0, anchor.timeIntervalSince(state.startedAt)) / 7 + Double(seed % 1000) * 2 * .pi / 1000
    }

    var meta: String {
        var parts = [server]
        if let model = brief?.modelWord { parts.append(model) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What the card says under its line, by priority: the ask, the agent's last words once it
    /// has finished, or nothing.
    var askLead: String? { LiveActivityHeadline.askLead(state.reading) }
    var ask: String? { askLead == nil ? nil : brief?.ask }
    var said: String? { state.isSettled ? brief?.said : nil }
    var counts: String? { brief?.countsLine(toolCount: state.toolCount) }

    /// The right of the card's foot: how full the context is while the turn runs, and once it has
    /// ended whatever its line has not already said — a finished line counts the tools and the
    /// files, so only the lines they changed are left.
    var footNote: String? {
        if isLive { return contextLine ?? counts }
        if state.reading == .finished { return brief?.linesChanged }
        return counts
    }

    var contextLine: String? {
        guard let fill = brief?.fill, isLive else { return nil }
        return Localized.text("%lld%% context", Int((fill * 100).rounded()))
    }

    func steps(_ limit: Int) -> [LiveActivityStep] {
        LiveActivityHeadline.listed(
            brief: brief, detail: state.reading, settled: state.isSettled, limit: limit)
    }

    var accessibilitySummary: String {
        [title, look.word, headline].joined(separator: ", ")
    }

    /// A stable seed per conversation: Swift's own hash is salted per process, and the motes must
    /// sit in the same places on every redraw.
    private static func fnv(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }
}

/// The card on the Lock Screen, in the size the person chose, drawn the way a wall tile is.
struct LockScreenCard: View {
    let model: CardModel
    let size: LiveActivitySize
    /// Draws the wall's ground whatever the environment says: the app's own previews are not on a
    /// Lock Screen, and there is no container behind them to say so.
    var drawsGround = false

    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.isLuminanceReduced) private var reduced

    static let corner: CGFloat = 22
    static let margin: CGFloat = 14
    static let largeHeight: CGFloat = 160
    /// The vertical margin of the compact and large cards: the compact one is a single row, and
    /// the large one spends every point it can on the tile.
    static let largeMargin: CGFloat = 12

    var body: some View {
        content
            .padding(.horizontal, Self.margin)
            .padding(.vertical, size.cardSize == .standard ? Self.margin : Self.largeMargin)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if showsBackground || drawsGround {
                    CardGround(
                        inks: model.inks, ink: model.ink, phase: model.phase, seed: model.seed,
                        live: model.isLive)
                }
            }
            .overlay {
                if model.ultra { CardAura(turn: model.phase * 2, corner: Self.corner) }
            }
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var content: some View {
        switch size.cardSize {
        case .compact: CompactCard(model: model)
        case .standard: StandardCard(model: model)
        case .large, .board:
            ViewThatFits(in: .vertical) {
                ForEach(0..<LargeCard.levels, id: \.self) { level in
                    LargeCard(model: model, level: level)
                }
                StandardCard(model: model)
            }
            .frame(height: Self.largeHeight - Self.largeMargin * 2, alignment: .top)
            .mask { Self.foot }
        }
    }

    /// Cuts only what a level spills below the tile's foot: the orb's rainbow and glow reach past
    /// its frame into the margins, and a plain clip would shave them off the side and the top.
    private static var foot: some View {
        Rectangle()
            .padding(EdgeInsets(top: -largeMargin, leading: -margin, bottom: 0, trailing: -margin))
    }
}

/// One slim row: the orb, the conversation and its line, and the clock.
struct CompactCard: View {
    let model: CardModel

    var body: some View {
        HStack(spacing: 12) {
            CardOrb(model: model, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(model.inks.text)
                    .lineLimit(1)
                CardHeadline(model: model, font: .footnote.weight(.medium), lines: 1, tinted: true)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                CardClock(model: model, size: 13, as: .footnote)
                CardWord(model: model)
                    .font(.caption2)
            }
        }
    }
}

/// The line in large type, who answers, and the turn's pulse.
struct StandardCard: View {
    let model: CardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(model: model, orb: 36)
            CardHeadline(model: model, font: .title3.weight(.semibold), lines: 2, tinted: false)
            if let ask = model.ask {
                Text(ask)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(model.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            CardFoot(model: model)
        }
    }
}

/// The whole tile: the line, then what it waits on, or the turn in short and how it ended or its
/// plan and latest steps, over its pulse. `level` is how much it gives up to fit the platform's 160
/// points: none at 0, then a step at a time, the plan, and the ask's and the last words' lines. A
/// telling is what the person chose the large card for, so the steps, the plan and the last words
/// give way to it before its sentence does, and the line keeps one line before the telling goes.
struct LargeCard: View {
    let model: CardModel
    let level: Int

    static let levels = 7
    private static let toldLines = [2, 2, 2, 2, 2, 1, 1]

    private var told: LiveActivityTelling? { model.ask == nil ? model.telling : nil }
    private var steps: Int { told == nil ? max(0, 3 - level) : max(0, 2 - level) }
    private var plan: Bool { level < (told == nil ? 4 : 3) }
    private var askLines: Int { max(1, 4 - level) }
    private var saidLines: Int {
        guard told == nil else { return max(0, 2 - level) }
        return level < 3 ? 3 : (level < 5 ? 2 : 1)
    }
    private var headlineLines: Int { told != nil && level >= 3 ? 1 : 2 }
    /// The line a size down beside a telling, which is the second voice on the tile.
    private var headlineFont: Font { told == nil ? .title3.weight(.semibold) : .headline }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            CardHeader(model: model, orb: 32)
            CardHeadline(model: model, font: headlineFont, lines: headlineLines, tinted: false)
            VStack(alignment: .leading, spacing: 4) {
                if let told {
                    CardTelling(
                        telling: told, inks: model.inks, lines: Self.toldLines[min(level, Self.levels - 1)])
                }
                if let lead = model.askLead, let ask = model.ask {
                    CardAsk(lead: lead, ask: ask, ink: model.ink, lines: askLines)
                } else if model.state.isSettled {
                    if saidLines > 0 { CardEnding(model: model, lines: saidLines) }
                } else {
                    if plan, let board = model.brief?.plan {
                        CardPlan(plan: board, ink: model.ink, inks: model.inks)
                    }
                    CardSteps(steps: model.steps(steps), inks: model.inks, ink: model.ink)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            CardFoot(model: model, saysWords: false)
        }
    }
}

/// The orb, the conversation's name, the word for its state with the machine and the model, and
/// the clock.
struct CardHeader: View {
    let model: CardModel
    let orb: CGFloat

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            CardOrb(model: model, size: orb)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(model.inks.text)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    CardWord(model: model)
                    if !model.meta.isEmpty {
                        Text("·").foregroundStyle(model.inks.dim)
                        Text(model.meta).foregroundStyle(model.inks.dim).lineLimit(1)
                    }
                }
                .font(.caption2)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                CardClock(model: model, size: 16, as: .callout)
                if let endedAt = model.state.endedAt {
                    EndedAgo(endedAt: endedAt)
                        .font(.caption2)
                        .foregroundStyle(model.inks.dim)
                }
            }
        }
    }
}

/// The wall's word for the card's state, in its ink; a turn waiting on the person and a card that
/// has heard nothing count how long beside it.
struct CardWord: View {
    let model: CardModel

    @ScaledMetric(relativeTo: .caption2) private var size: CGFloat = 11

    var body: some View {
        Group {
            if model.unheard {
                Text(String(localized: "Waiting for updates…"))
            } else if let since = model.quietSince ?? (model.state.isWaitingOnYou ? model.brief?.moved : nil) {
                HStack(spacing: 4) {
                    Text(model.look.word)
                    RunningClock(
                        start: since, size: size, weight: .regular, ink: model.ink, alone: true, alignment: .leading)
                }
            } else {
                Text(model.look.word)
            }
        }
        .foregroundStyle(model.ink)
        .monospacedDigit()
        .lineLimit(1)
        .contentTransition(.opacity)
    }
}

/// The card's line. A new line pushes the old one up, the wall's step landing.
struct CardHeadline: View {
    let model: CardModel
    let font: Font
    let lines: Int
    let tinted: Bool

    @Environment(\.isLuminanceReduced) private var reduced

    var body: some View {
        Text(model.headline)
            .font(font)
            .foregroundStyle(tinted ? model.ink : model.inks.text)
            .lineLimit(lines)
            .minimumScaleFactor(0.8)
            .id(model.headline)
            .transition(.push(from: .bottom))
            .animation(CardMotion.spring(reduced), value: model.headline)
    }
}

extension View {
    /// Says `words` for everything in here, and nothing of its own. Hiding the parts, or ignoring
    /// them, still has the system work out each text's words, each symbol's name and what each
    /// clock reads for every state it archives; standing one text in for them all does not.
    func spoken(_ words: String) -> some View {
        accessibilityRepresentation { Text(verbatim: words) }
    }
}

/// A clock that counts up from `start`, drawn by the system between updates.
///
/// This style and not a timer interval, though both draw the same digits: an interval is resolved
/// through the format machinery once for each clock, presentation and state the system archives,
/// and six of them were four fifths of what a board cost the phone at every update. An interval is
/// also as wide as its last value, so one towards the distant future asked for two thousand years
/// of room and the Lock Screen showed the card black.
///
/// It stands in a column as wide as what it will come to read and never shrinks to fit one: a clock
/// allowed to is set at one size after another until it does, for every state again, which was half
/// of what the rest of a board cost.
struct RunningClock: View {
    let start: Date
    /// The height of its type, in points.
    let size: CGFloat
    var weight = Font.Weight.semibold
    let ink: Color
    /// Whether nothing is expected to redraw the card for hours, so the clock needs the room for them
    /// from the start.
    var alone = false
    var alignment = Alignment.trailing

    var body: some View {
        Text(min(start, Date()), style: .timer)
            .font(.system(size: size, weight: weight))
            .monospacedDigit()
            .foregroundStyle(ink)
            .lineLimit(1)
            .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
            .frame(width: Self.width(ran: Date().timeIntervalSince(start), size: size, alone: alone), alignment: alignment)
    }

    /// The column's width: minutes and seconds, or hours too from ten minutes before the hour, so a
    /// clock that passes it between two updates still fits.
    static func width(ran: TimeInterval, size: CGFloat, alone: Bool = false) -> CGFloat {
        let digits: CGFloat = ran < 3000 && !alone ? 3.1 : (ran < 35_400 ? 4.4 : 5.2)
        return (digits * size).rounded(.up)
    }

    /// How long a turn ran, in the digits its clock stopped at.
    static func stopped(from start: Date, to end: Date) -> String {
        let ran = Duration.seconds(max(0, end.timeIntervalSince(start)).rounded(.down))
        return ran.formatted(.time(pattern: ran < .seconds(3600) ? .minuteSecond : .hourMinuteSecond))
    }
}

/// The turn's clock: running while it works, stopped where it stopped once it ended.
struct CardClock: View {
    let model: CardModel

    @ScaledMetric private var size: CGFloat

    /// A clock `size` points tall in the usual type, growing with the reader's as `style` does.
    init(model: CardModel, size: CGFloat, as style: Font.TextStyle) {
        self.model = model
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    var body: some View {
        if let endedAt = model.state.endedAt {
            FrozenClock(startedAt: model.state.startedAt, endedAt: endedAt)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(model.ink)
                .frame(maxWidth: 64, alignment: .trailing)
        } else {
            RunningClock(
                start: model.state.startedAt, size: size, ink: model.inks.text.opacity(0.85), alone: model.isQuiet)
        }
    }
}

/// What a turn waits on, whole as far as the card has room: the command in the wall's monospaced
/// type under its small-capitals lead.
struct CardAsk: View {
    let lead: String
    let ask: String
    let ink: Color
    let lines: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(lead.uppercased())
                .font(.caption2.weight(.bold))
                .tracking(0.6)
                .foregroundStyle(ink)
            Text(ask)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(lines)
                .truncationMode(.middle)
        }
    }
}

/// The turn in short as the person's own model told it: its title under the model's mark in the
/// standing mark's ink, as every surface wears the model's words, and its sentence.
struct CardTelling: View {
    let telling: LiveActivityTelling
    let inks: CardInks
    let lines: Int

    @Environment(\.isLuminanceReduced) private var reduced

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(telling.heading)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(inks.thinking)
                .lineLimit(1)
            Text(telling.sentence)
                .font(.footnote)
                .foregroundStyle(inks.text.opacity(0.88))
                .lineLimit(lines)
        }
        .id(telling.sentence)
        .transition(.opacity)
        .animation(CardMotion.spring(reduced), value: telling.sentence)
    }
}

/// How the turn ended, past its line: what the agent said last, or the steps it ended on when it
/// said nothing.
struct CardEnding: View {
    let model: CardModel
    var lines = 2

    var body: some View {
        if let said = model.said {
            Text("\u{201C}\(said)\u{201D}")
                .font(.footnote)
                .foregroundStyle(model.inks.text.opacity(0.82))
                .lineLimit(lines)
        } else {
            CardSteps(steps: model.steps(max(lines - 1, 1)), inks: model.inks, ink: model.ink)
        }
    }
}

/// The agent's plan: how far through as a bar, and the item in hand.
struct CardPlan: View {
    let plan: LiveActivityPlan
    let ink: Color
    let inks: CardInks

    @Environment(\.isLuminanceReduced) private var reduced

    var body: some View {
        HStack(spacing: 8) {
            Text(plan.headline)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(inks.text.opacity(0.9))
                .contentTransition(.numericText())
                .fixedSize()
            FiniteGeometry { size in
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.opacity(0.18))
                    Capsule()
                        .fill(ink)
                        .frame(width: max(4, size.width * plan.fraction))
                }
            }
            .frame(width: 44, height: 4)
            .animation(CardMotion.spring(reduced), value: plan.fraction)
            if let current = plan.current {
                Text("▸ \(current)")
                    .font(.caption2)
                    .foregroundStyle(inks.text.opacity(0.75))
                    .lineLimit(1)
            }
        }
    }
}

/// The latest steps under the line, newest first and fading with age, each with the wall's mark:
/// a check for one that came back, a cross for one that failed, a dot for one still out.
struct CardSteps: View {
    let steps: [LiveActivityStep]
    let inks: CardInks
    let ink: Color

    @Environment(\.isLuminanceReduced) private var reduced

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                HStack(spacing: 5) {
                    Image(systemName: Self.symbol(step.state))
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(step.state == .failed ? inks.failed : ink)
                        .frame(width: 10)
                    Text(step.words)
                        .font(.caption)
                        .foregroundStyle(inks.text)
                        .lineLimit(1)
                }
                .opacity(1 - Double(index) * 0.22)
                .transition(.push(from: .top))
            }
        }
        .animation(CardMotion.spring(reduced), value: steps.map(\.id))
    }

    static func symbol(_ state: LiveActivityStep.State) -> String {
        switch state {
        case .running: return "circle.fill"
        case .done: return "checkmark"
        case .failed: return "xmark"
        case .stopped: return "stop.fill"
        }
    }
}

/// The card's foot: the pulse on the left — or, on a card with no room above for them, the agent's
/// last words — and the counts or how full the context is on the right.
struct CardFoot: View {
    let model: CardModel
    var saysWords = true

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if let beats = model.pulse {
                CardBeat(beats: beats, ink: model.ink, height: 12)
            } else if saysWords, let said = model.said {
                Text("\u{201C}\(said)\u{201D}")
                    .font(.caption2)
                    .foregroundStyle(model.inks.text.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let right = model.footNote {
                Text(right)
                    .font(.caption2)
                    .foregroundStyle(model.inks.dim)
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
        }
    }
}

/// How long ago the turn ended, in the reader's language and kept current by the system — the
/// line a card that has been waiting to be read owes whoever finally reads it.
struct EndedAgo: View {
    let endedAt: Date

    var body: some View {
        Text(
            .currentDate,
            format: .reference(to: endedAt, allowedFields: [.day, .hour, .minute], maxFieldCount: 1)
        )
        .lineLimit(1)
    }
}

/// The turn's clock, stopped where the turn stopped.
struct FrozenClock: View {
    let startedAt: Date
    let endedAt: Date

    var body: some View {
        Text(verbatim: RunningClock.stopped(from: startedAt, to: endedAt))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.trailing)
    }
}
