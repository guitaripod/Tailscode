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
/// line that counts the bands the way the board's own headline does.
struct BoardLockScreen: View {
    let model: BoardModel
    /// Draws the wall's ground whatever the environment says, for the app's own previews.
    var drawsGround = false

    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.dynamicTypeSize) private var typeSize

    static let gridFrom = 4
    private static let margin: CGFloat = 12

    var body: some View {
        if model.rows.count == 1, let only = model.rows.first {
            LockScreenCard(model: only, size: .large, drawsGround: drawsGround)
        } else {
            board
        }
    }

    /// The rows' own type is set in points and always leaves room for the headline, which grows with
    /// the reader's type; only past the usual sizes is it asked whether it still fits, because asking
    /// lays the whole board out once more for every state the system archives.
    @ViewBuilder private var fitted: some View {
        if typeSize <= .xLarge {
            content(header: true)
        } else {
            ViewThatFits(in: .vertical) {
                content(header: true)
                content(header: false)
            }
        }
    }

    private var board: some View {
        fitted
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
        .spoken(model.spoken)
    }
}

/// The clock of one row of a board, in type of a fixed size like the rest of its row, in a column
/// just wide enough for how long the turn has run.
struct BoardClock: View {
    let model: CardModel
    let size: CGFloat

    var body: some View {
        Group {
            if let endedAt = model.state.endedAt {
                Text(verbatim: RunningClock.stopped(from: model.state.startedAt, to: endedAt))
                    .foregroundStyle(model.ink)
            } else {
                RunningClock.text(from: model.state.startedAt)
                    .foregroundStyle(model.inks.text.opacity(0.85))
            }
        }
        .font(.system(size: size, weight: .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .multilineTextAlignment(.trailing)
    }

    /// The column's width: minutes and seconds, or hours too from ten minutes before the hour, so
    /// a clock that passes it between two updates still fits.
    static func width(_ model: CardModel, size: CGFloat) -> CGFloat {
        let ran = (model.state.endedAt ?? Date()).timeIntervalSince(model.state.startedAt)
        return ((ran < 3000 ? 3.1 : 4.4) * size).rounded(.up)
    }
}

/// One of two or three rows: the orb, the conversation and its line in its ink, the clock and the
/// last minute's pulse while it works.
struct BoardRow: View {
    let model: CardModel

    static let height: CGFloat = 28
    private static let beat: CGFloat = 9

    private var beats: [Int]? {
        guard model.isLive, !model.state.isWaitingOnYou, let beats = model.brief?.beats, !beats.isEmpty else { return nil }
        return model.quietSince == nil ? beats : beats.map { _ in 0 }
    }

    var body: some View {
        let beats = beats
        let clock = BoardClock.width(model, size: 12)
        let pulse = beats.map { CardBeat.width($0.count) } ?? clock
        PlacedLayout(height: Self.height, places: { width in
            let orb = Self.height, words = orb + 10
            return [
                .init(frame: CGRect(x: 0, y: 0, width: orb, height: orb)),
                .init(frame: CGRect(x: words, y: 0, width: width - words - clock - 6, height: 15)),
                .init(frame: CGRect(x: words, y: 15, width: width - words - pulse - 6, height: 13)),
                .init(
                    frame: CGRect(x: width - clock, y: 0, width: clock, height: beats == nil ? Self.height : 16),
                    anchor: .trailing),
                .init(
                    frame: CGRect(x: width - pulse, y: Self.height - Self.beat, width: pulse, height: Self.beat),
                    anchor: .trailing),
            ]
        }) {
            CardOrb(model: model, size: Self.height)
            Text(model.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(model.inks.text)
                .lineLimit(1)
            CardHeadline(model: model, font: .system(size: 10, weight: .medium), lines: 1, tinted: true)
            BoardClock(model: model, size: 12)
            if let beats { CardBeat(beats: beats, ink: model.ink, height: Self.beat) }
        }
        .spoken(model.accessibilitySummary)
    }
}

/// Four to six rows as the wall's tiles, two to a row, each opening its own chat.
struct BoardGrid: View {
    let model: BoardModel

    var body: some View {
        let count = model.rows.count, lines = CGFloat((count + 1) / 2)
        PlacedLayout(height: lines * BoardTile.height + (lines - 1) * Self.gap, places: { width in
            let tile = (width - Self.gap) / 2
            return (0..<count).map { index in
                .init(
                    frame: CGRect(
                        x: CGFloat(index % 2) * (tile + Self.gap), y: CGFloat(index / 2) * (BoardTile.height + Self.gap),
                        width: tile, height: BoardTile.height))
            }
        }) {
            ForEach(Array(zip(model.ids, model.rows)), id: \.0) { id, row in
                if let url = BoardModel.url(id) {
                    Link(destination: url) { BoardTile(model: row) }
                }
            }
        }
    }

    private static let gap: CGFloat = 5
}

/// One tile of the grid: the orb, the name and the clock, and the line in the state's ink, on the
/// wall's faint plate with its ink at the edge.
struct BoardTile: View {
    let model: CardModel

    static let corner: CGFloat = 10

    static let height: CGFloat = 30
    private static let orb: CGFloat = 22, side: CGFloat = 7

    var body: some View {
        let clock = BoardClock.width(model, size: 11)
        PlacedLayout(height: Self.height, places: { width in
            let words = Self.side + Self.orb + 7, end = width - Self.side
            return [
                .init(frame: CGRect(x: Self.side, y: 4, width: Self.orb, height: Self.orb)),
                .init(frame: CGRect(x: words, y: 3, width: end - words - clock - 4, height: 13)),
                .init(frame: CGRect(x: words, y: 16, width: end - words, height: 11)),
                .init(frame: CGRect(x: end - clock, y: 3, width: clock, height: 13), anchor: .trailing),
            ]
        }) {
            CardOrb(model: model, size: Self.orb)
            Text(model.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(model.inks.text)
                .lineLimit(1)
            CardHeadline(model: model, font: .system(size: 9, weight: .medium), lines: 1, tinted: true)
            BoardClock(model: model, size: 11)
        }
        .background(
            RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                .fill(model.inks.text.opacity(0.06)))
        .overlay(
            RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                .strokeBorder(model.ink.opacity(0.28), lineWidth: 0.75))
        .overlay {
            if model.ultra { CardAura(turn: model.phase * 2, corner: Self.corner) }
        }
        .spoken(model.accessibilitySummary)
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
                    SmallBoardRow(model: row.model)
                }
            }
            .padding(8)
            .environment(\.colorScheme, .dark)
        }
    }
}

/// One row of the board on Apple Watch and in CarPlay: the orb, the conversation and its clock.
private struct SmallBoardRow: View {
    let model: CardModel

    private static let height: CGFloat = 16

    var body: some View {
        let clock = BoardClock.width(model, size: 11)
        PlacedLayout(height: Self.height, places: { width in
            let words = Self.height + 6
            return [
                .init(frame: CGRect(x: 0, y: 0, width: Self.height, height: Self.height)),
                .init(frame: CGRect(x: words, y: 0, width: width - words - clock - 2, height: Self.height)),
                .init(frame: CGRect(x: width - clock, y: 0, width: clock, height: Self.height), anchor: .trailing),
            ]
        }) {
            CardOrb(model: model, size: Self.height)
            Text(model.title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(model.inks.text)
                .lineLimit(1)
            BoardClock(model: model, size: 11)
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
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(model.ledRows.prefix(Self.shown)), id: \.id) { row in
                if let url = BoardModel.url(row.id) {
                    Link(destination: url) { IslandRow(model: row.model) }
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
        .environment(\.colorScheme, .dark)
    }
}

/// One row under the expanded island: the dot, the conversation, its line and its clock.
private struct IslandRow: View {
    let model: CardModel

    private static let height: CGFloat = 18

    var body: some View {
        let clock = BoardClock.width(model, size: 11)
        PlacedLayout(height: Self.height, places: { width in
            let words = Self.height + 8, room = width - words - clock - 4
            let title = (room * 0.5).rounded()
            return [
                .init(frame: CGRect(x: 0, y: 0, width: Self.height, height: Self.height)),
                .init(frame: CGRect(x: words, y: 0, width: title, height: Self.height)),
                .init(frame: CGRect(x: words + title + 8, y: 0, width: room - title - 8, height: Self.height)),
                .init(frame: CGRect(x: width - clock, y: 0, width: clock, height: Self.height), anchor: .trailing),
            ]
        }) {
            IslandDot(model: model, size: Self.height)
            Text(model.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            CardHeadline(model: model, font: .system(size: 10, weight: .medium), lines: 1, tinted: true)
            BoardClock(model: model, size: 11)
        }
        .spoken(model.accessibilitySummary)
    }
}
