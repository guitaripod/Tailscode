import SwiftUI
import TailscodeCore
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

    /// The rows with the lead first and the rest in the board's order.
    var ledRows: [(id: String, model: CardModel)] {
        let all = Array(zip(ids, rows)).map { (id: $0.0, model: $0.1) }
        guard let leadID, let index = all.firstIndex(where: { $0.id == leadID }) else { return all }
        var ordered = all
        let lead = ordered.remove(at: index)
        return [lead] + ordered
    }

    var bands: [(band: LiveActivityBoard.Band, count: Int)] {
        LiveActivityBoard.counts(
            rows.map { LiveActivityBoard.Band(detail: $0.state.reading, settled: $0.state.isSettled) })
    }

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
/// two or three rows are the Agents board's list, and four to six are the wall's grid, under a
/// line that counts the bands the way the board's own headline does.
struct BoardLockScreen: View {
    let model: BoardModel
    /// Draws the wall's ground whatever the environment says, for the app's own previews.
    var drawsGround = false

    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    static let gridFrom = 4
    private static let margin: CGFloat = 12

    var body: some View {
        if model.rows.count == 1, let only = model.rows.first {
            LockScreenCard(model: only, size: .large, drawsGround: drawsGround)
        } else {
            board
        }
    }

    private var board: some View {
        ViewThatFits(in: .vertical) {
            content(header: true)
            content(header: false)
        }
        .frame(maxHeight: LockScreenCard.largeHeight - Self.margin * 2, alignment: .top)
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

    private func content(header: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if header { BoardHeader(model: model) }
            if model.rows.count >= Self.gridFrom {
                BoardGrid(model: model)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(zip(model.ids, model.rows)), id: \.0) { id, row in
                        if let url = BoardModel.url(id) {
                            Link(destination: url) { BoardRow(model: row) }
                        }
                    }
                }
            }
        }
    }
}

/// The board's headline: how many need the person, are working, went wrong and are done, each in
/// its band's ink, with how many more it holds and the machine. A narrow one says only its leading
/// band.
struct BoardHeader: View {
    let model: BoardModel
    var narrow = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(model.bands.prefix(narrow ? 1 : 4).enumerated()), id: \.offset) { index, entry in
                if index > 0 { Text(verbatim: "·").foregroundStyle(model.inks.dim) }
                Text(entry.band.words(entry.count)).foregroundStyle(model.ink(entry.band))
            }
            Spacer(minLength: 6)
            if !narrow {
                if model.hidden > 0 {
                    Text(Localized.text("+%lld more", model.hidden)).foregroundStyle(model.inks.dim)
                    Text(verbatim: "·").foregroundStyle(model.inks.dim)
                }
                Text(model.server).foregroundStyle(model.inks.dim)
            }
        }
        .font(.caption.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
}

/// One of two or three rows: the orb, the conversation and its line in its ink, the clock and the
/// last minute's pulse while it works.
struct BoardRow: View {
    let model: CardModel

    var body: some View {
        HStack(spacing: 10) {
            CardOrb(model: model, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(model.inks.text)
                    .lineLimit(1)
                CardHeadline(model: model, font: .system(size: 10, weight: .medium), lines: 1, tinted: true)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                CardClock(model: model, font: .caption.weight(.semibold))
                if model.isLive, !model.state.isWaitingOnYou, let beats = model.brief?.beats, !beats.isEmpty {
                    CardBeat(
                        beats: model.quietSince == nil ? beats : beats.map { _ in 0 }, ink: model.ink,
                        height: 9)
                }
            }
        }
        .frame(maxHeight: 40)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.accessibilitySummary)
    }
}

/// Four to six rows as the wall's tiles, two to a row, each opening its own chat.
struct BoardGrid: View {
    let model: BoardModel

    private let columns = [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 5) {
            ForEach(Array(zip(model.ids, model.rows)), id: \.0) { id, row in
                if let url = BoardModel.url(id) {
                    Link(destination: url) { BoardTile(model: row) }
                }
            }
        }
    }
}

/// One tile of the grid: the orb, the name and the clock, and the line in the state's ink, on the
/// wall's faint plate with its ink at the edge.
struct BoardTile: View {
    let model: CardModel

    static let corner: CGFloat = 10

    var body: some View {
        HStack(spacing: 7) {
            CardOrb(model: model, size: 22)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(model.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(model.inks.text)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    CardClock(model: model, font: .caption2.weight(.semibold))
                        .frame(maxWidth: 40, alignment: .trailing)
                }
                CardHeadline(model: model, font: .system(size: 9, weight: .medium), lines: 1, tinted: true)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                .fill(model.inks.text.opacity(0.06)))
        .overlay(
            RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                .strokeBorder(model.ink.opacity(0.28), lineWidth: 0.75))
        .overlay {
            if model.ultra { CardAura(turn: model.phase * 2, corner: Self.corner) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.accessibilitySummary)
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
                ForEach(Array(model.ledRows.prefix(2)), id: \.id) { row in
                    HStack(spacing: 6) {
                        CardOrb(model: row.model, size: 16)
                        Text(row.model.title)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(model.inks.text)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        CardClock(model: row.model, font: .caption2.weight(.semibold))
                    }
                }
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

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(model.rows.prefix(Self.shown).enumerated()), id: \.offset) { _, row in
                Circle()
                    .fill(row.ink)
                    .frame(width: 7, height: 7)
                    .opacity(row.unheard ? 0.45 : 1)
            }
            let more = model.rows.count + model.hidden - Self.shown
            if more > 0 {
                Text(verbatim: "+\(more)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(model.inks.dim)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(model.bands.map { $0.band.words($0.count) }.joined(separator: ", "))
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
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(model.ledRows.prefix(Self.shown)), id: \.id) { row in
                if let url = BoardModel.url(row.id) {
                    Link(destination: url) {
                        HStack(spacing: 8) {
                            IslandDot(model: row.model, size: 18)
                            Text(row.model.title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            CardHeadline(model: row.model, font: .system(size: 10, weight: .medium), lines: 1, tinted: true)
                            Spacer(minLength: 4)
                            CardClock(model: row.model, font: .caption2.weight(.semibold))
                                .frame(maxWidth: 44, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
        .environment(\.colorScheme, .dark)
    }
}
