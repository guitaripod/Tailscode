import SwiftUI
#if !CORE_BY_PATH
    import TailscodeCore
#endif
import WidgetKit

/// One board read once for every presentation that draws it: each row as the card it would be on
/// its own, in the board's order, and how many it has no room for.
struct BoardModel {
    let rows: [CardModel]
    let ids: [String]
    let hidden: Int
    let server: String
    let inks: CardInks
    /// The row the last alert was about, which the island leads with.
    let news: String?

    init(
        state: BoardActivityAttributes.ContentState, server: String, isStale: Bool, now: Date = Date(),
        telling: (String) -> LiveActivityTelling? = { _ in nil }, inks: CardInks = .current
    ) {
        let alone = state.rows.count == 1
        rows = state.rows.map { row in
            CardModel(
                state: row.card, title: row.card.title ?? "", server: server,
                isStale: Self.isQuiet(row.card, boardStale: isStale, now: now), seedKey: row.id,
                telling: alone ? telling(row.id) : nil, inks: inks)
        }
        ids = state.rows.map(\.id)
        hidden = state.hidden?.count ?? 0
        self.server = server
        self.inks = inks
        news = state.news
    }

    /// Whether a live row has heard nothing for the wall's quiet threshold. The board goes stale
    /// when its first row would, so each row asks its own clock, and a row that never said when it
    /// moved takes the board's word.
    private static func isQuiet(_ card: ChatActivityAttributes.ContentState, boardStale: Bool, now: Date) -> Bool {
        guard !card.isSettled, !card.isWaitingOnYou else { return false }
        guard let moved = card.brief?.moved else { return boardStale }
        return LiveActivityQuiet.since(moved: moved, now: now) != nil
    }

    /// The row the island leads with: the one an alert is about, or the board's first.
    var lead: CardModel? {
        if let news, let index = ids.firstIndex(of: news) { return rows[index] }
        return rows.first
    }

    var leadID: String? {
        if let news, ids.contains(news) { return news }
        return ids.first
    }

    /// The rows in the board's order, each with its chat.
    var named: [(id: String, model: CardModel)] { Array(zip(ids, rows)).map { (id: $0.0, model: $0.1) } }

    /// The rows with the lead first and the rest in the board's order.
    var ledRows: [(id: String, model: CardModel)] {
        let all = named
        guard let leadID, let index = all.firstIndex(where: { $0.id == leadID }) else { return all }
        var ordered = all
        let lead = ordered.remove(at: index)
        return [lead] + ordered
    }

    var bands: [(band: LiveActivityBoard.Band, count: Int)] {
        LiveActivityBoard.counts(
            rows.map { LiveActivityBoard.Band(detail: $0.state.reading, settled: $0.state.isSettled) })
    }

    /// The bands as a screen reader says them.
    var spoken: String { bands.map { $0.band.words($0.count) }.joined(separator: ", ") }

    var isLive: Bool { rows.contains(where: \.isLive) }

    func ink(_ band: LiveActivityBoard.Band) -> Color {
        switch band {
        case .needsYou: return inks.needs
        case .working: return inks.working
        case .failed: return inks.failed
        case .done: return inks.finished
        }
    }

    static func url(_ id: String) -> URL? { URL(string: "tailscode://session/\(id)") }
    static let agentsURL = URL(string: "tailscode://agents")
}

/// The board where the system shows the Lock Screen presentation: the Lock Screen and StandBy, and
/// the small family's own layout on Apple Watch and in CarPlay.
struct BoardCardView: View {
    let model: BoardModel

    @Environment(\.activityFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .small: SmallBoard(model: model)
            default: BoardLockScreen(model: model)
            }
        }
        .activityBackgroundTint(model.inks.deep)
        .activitySystemActionForegroundColor(model.inks.text)
    }
}

/// The board on the Lock Screen, in the platform's 160 points: a board of one is the large card,
/// two or three rows are a list, and four to six are a grid, under a
/// line that counts the bands the way the board's own headline does. The rows' type is set in points
/// and the headline's grows with the reader's, so whether it still has room is worked out and never
/// tried: trying lays the whole board out once more for every state the system keeps.
struct BoardLockScreen: View {
    let model: BoardModel
    /// Draws the wall's ground whatever the environment says, for the app's own previews.
    var drawsGround = false

    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @ScaledMetric(relativeTo: .caption) private var headline: CGFloat = 16

    static let gridFrom = 4
    private static let margin: CGFloat = 12
    private static let gap: CGFloat = 5
    private static let room = LockScreenCard.largeHeight - margin * 2

    var body: some View {
        if model.rows.count == 1, let only = model.rows.first {
            LockScreenCard(model: only, size: .large, drawsGround: drawsGround)
        } else {
            board
        }
    }

    private var board: some View {
        let style: BoardRowStyle = model.rows.count >= Self.gridFrom ? .tiles : .list
        return VStack(alignment: .leading, spacing: Self.gap) {
            if headline + Self.gap + style.height(model.rows.count) <= Self.room { BoardHeader(model: model) }
            BoardRows(rows: model.named, style: style)
        }
        .frame(maxHeight: Self.room, alignment: .top)
        .padding(.horizontal, LockScreenCard.margin)
        .padding(.vertical, Self.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if showsBackground || drawsGround, let lead = model.lead {
                CardGround(
                    inks: model.inks, ink: lead.ink, phase: lead.phase, seed: lead.seed,
                    live: model.isLive)
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

/// The board's headline: how many need the person, are working, went wrong and are done, each in
/// its band's ink, with how many more it holds and the machine. A narrow one says only its leading
/// band.
struct BoardHeader: View {
    let model: BoardModel
    var narrow = false

    var body: some View {
        HStack(spacing: 6) {
            counts
            Spacer(minLength: 0)
            if !narrow { Text(verbatim: place).foregroundStyle(model.inks.dim) }
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .spoken(model.spoken)
    }

    /// The bands as one text, each in its ink.
    private var counts: Text {
        model.bands.prefix(narrow ? 1 : 4).enumerated().reduce(Text(verbatim: "")) { said, next in
            let (index, entry) = next
            let words = Text(verbatim: entry.band.words(entry.count)).foregroundStyle(model.ink(entry.band))
            return index == 0 ? words : said + Text(verbatim: " · ").foregroundStyle(model.inks.dim) + words
        }
    }

    private var place: String {
        model.hidden > 0 ? Localized.text("+%lld more", model.hidden) + " · " + model.server : model.server
    }
}

/// The board on Apple Watch and in CarPlay: a board of one is the small card; more say their
/// bands over the two rows that lead.
struct SmallBoard: View {
    let model: BoardModel

    var body: some View {
        if model.rows.count == 1, let only = model.rows.first {
            SmallCard(model: only)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                BoardHeader(model: model, narrow: true)
                BoardRows(rows: Array(model.ledRows.prefix(2)), style: .small)
            }
            .padding(8)
            .environment(\.colorScheme, .dark)
        }
    }
}

/// The compact island's trailing side for a board: a board of one keeps its clock; more show a lit
/// dot for each row in its ink, the wall in miniature, and nothing where iOS 27 draws the island
/// narrow.
struct BoardIslandTrailing: View {
    let model: BoardModel

    var body: some View {
        if model.rows.count == 1, let only = model.rows.first {
            IslandTrailing(model: only)
        } else if #available(iOS 27.0, *) {
            NarrowAwareDots(model: model)
        } else {
            BoardDots(model: model)
        }
    }
}

@available(iOS 27.0, *)
private struct NarrowAwareDots: View {
    let model: BoardModel

    @Environment(\.isDynamicIslandLimitedInWidth) private var limited

    var body: some View {
        if limited { EmptyView() } else { BoardDots(model: model) }
    }
}

struct BoardDots: View {
    let model: BoardModel

    static let shown = 4
    private static let dot: CGFloat = 7, step: CGFloat = 10

    private var lit: [CardModel] { Array(model.rows.prefix(Self.shown)) }
    private var more: Int { model.rows.count + model.hidden - Self.shown }
    private var width: CGFloat { CGFloat(lit.count) * Self.step - 3 + (more > 0 ? (more > 9 ? 23 : 17) : 0) }

    var body: some View {
        Canvas { context, size in
            for (index, row) in lit.enumerated() {
                let place = CGRect(
                    x: CGFloat(index) * Self.step, y: (size.height - Self.dot) / 2, width: Self.dot, height: Self.dot)
                context.fill(Path(ellipseIn: place), with: .color(row.ink.opacity(row.unheard ? 0.45 : 1)))
            }
            guard more > 0 else { return }
            context.draw(
                Text(verbatim: "+\(more)").font(.system(size: 11, weight: .semibold)).foregroundStyle(model.inks.dim),
                at: CGPoint(x: size.width, y: size.height / 2), anchor: .trailing)
        }
        .frame(width: width, height: 16)
        .spoken(model.spoken)
    }
}

/// The expanded island's centre for a board of several: the bands and the machine.
struct BoardIslandTitle: View {
    let model: BoardModel

    var body: some View {
        BoardHeader(model: model)
            .padding(.top, 6)
    }
}

/// The expanded island's foot for a board of several: the row an alert is about first, then the
/// rest, as many as the island holds, each opening its chat.
struct BoardIslandRows: View {
    let model: BoardModel

    static let shown = 4

    var body: some View {
        BoardRows(rows: Array(model.ledRows.prefix(Self.shown)), style: .island)
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
        .environment(\.colorScheme, .dark)
    }
}
