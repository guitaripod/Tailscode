import CodingAgentKit
import Foundation

/// One chapter as the panel lists it: its number, its name, what it came to, where it sits in the
/// conversation, and the message it began at. A compaction the conversation went through is a line
/// of the same shape between the chapters, numbered among the compactions.
public struct ChapterLine: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case chapter
        case compaction
    }

    public let id: String
    public let kind: Kind
    public let number: Int
    public let title: String
    public let gist: String?
    /// The person's messages it spans and when: "Turns 4–9 · 15:15–16:02", "From turn 13 · since
    /// 16:10". For a compaction, what it traded and when: "311.6k → 16.4k tokens · 14:02".
    public let span: String
    /// Who named it, said only when it was not the server's own model or the first message.
    public let note: String?
    /// The message the chapter began at, or the compaction's seam; a jump goes there.
    public let anchorID: String?
    public let isCurrent: Bool
    /// Everything above in one sentence for a screen reader, number and place first.
    public let spoken: String

    public var isCompaction: Bool { kind == .compaction }

    /// The symbol a compaction line wears where a chapter wears its number, the seam's own.
    public static let compactionSymbol = "arrow.down.right.and.arrow.up.left"
}

/// A compaction found in the transcript: the message its seam is on, when, and what it traded.
public struct CompactionMark: Sendable, Hashable {
    public let messageID: String
    public let at: Date
    public let compaction: Compaction
    /// The person's message the agent was at work on, nil above the first one a client holds.
    public let promptID: String?

    public init(messageID: String, at: Date, compaction: Compaction, promptID: String? = nil) {
        self.messageID = messageID
        self.at = at
        self.compaction = compaction
        self.promptID = promptID
    }

    /// Every compaction in a transcript, oldest first. Walks every message, so it is for a reading
    /// taken when the panel opens or when ``CompactionTally`` counts what it has not seen.
    public static func marks(in messages: some Collection<ChatMessage>) -> [CompactionMark] {
        var marks: [CompactionMark] = []
        var promptID: String?
        for message in messages {
            if message.role == .user { promptID = message.id }
            marks.append(contentsOf: Self.marks(in: message, promptID: promptID))
        }
        return marks
    }

    static func marks(in message: ChatMessage, promptID: String?) -> [CompactionMark] {
        var marks: [CompactionMark] = []
        for part in message.parts {
            guard case .compaction(let compaction) = part.kind else { continue }
            marks.append(CompactionMark(
                messageID: message.id, at: message.createdAt, compaction: compaction, promptID: promptID))
        }
        return marks
    }
}

/// Where a jump to a message lands when the message draws nothing of its own: a compaction in the
/// middle of a turn is inside that turn's Ironwit, so the reader is taken to the card.
public enum ChapterLanding {
    /// The row ids of the cards `messageID` may be in, nearest first: one for each message from it
    /// back to the person's own, because a turn's card is named by the message the turn began at.
    public static func cards(holding messageID: String, in messages: [ChatMessage]) -> [String] {
        guard let position = messages.lastIndex(where: { $0.id == messageID }) else { return [] }
        return messages[...position].reversed().prefix { $0.role != .user }
            .map { NeuralOpenPolicy.rowID(turnID: $0.id) }
    }
}

/// One piece of the strip that draws the conversation's chapters to scale.
public struct ChapterStripPiece: Sendable, Hashable {
    public let number: Int
    public let share: Double
    public let isCurrent: Bool
}

/// The heading a transcript draws above the message a chapter began at.
public struct ChapterHeading: Sendable, Hashable {
    public let number: Int
    public let title: String
    /// "Chapter 3", the line's small label.
    public let label: String
    /// When it began, the way a clock reads it: "16:10", or the day too when that was not today.
    public let time: String
    public let spoken: String
}

/// How a conversation got where it is: the chapters a server keeps, read for the panel, the band
/// and the transcript's headings. Built from the chapter list alone — never by walking the
/// transcript — so nothing here costs the size of the conversation.
public struct ChapterReading: Sendable, Hashable {
    /// The chapters alone.
    public let lines: [ChapterLine]
    /// The compactions alone, oldest first, those of one turn on one line.
    public let compactions: [ChapterLine]
    /// What the panel lists: the chapters and the compactions between them, in the order they
    /// happened.
    public let entries: [ChapterLine]
    /// The panel's name: "Chapters", or "Compactions" for a conversation that has no chapters to
    /// tell but has been compacted.
    public let title: String
    /// "3 chapters · 2 compactions · since 13:05".
    public let header: String
    /// The band's and facts row's words: "3 chapters", or "2 compactions" when there are no
    /// chapters to count.
    public let fact: String
    /// The chapters drawn to scale by the person's messages in each, or nil when there are too
    /// many to draw as more than slivers — the list says the same thing then.
    public let strip: [ChapterStripPiece]?

    /// The strip draws at most this many chapters.
    public static let stripLimit = 12
    /// No piece of the strip is drawn thinner than this share, so a one-message chapter is still a
    /// mark a finger or a pointer can find.
    public static let stripFloor = 0.04

    /// Whether there is a story to tell: one chapter is only the title again, but a single
    /// compaction is a place in a long conversation worth going back to.
    public var isShown: Bool { Self.isShown(chapters: lines.count, compactions: compactions.count) }

    public static func isShown(chapters: Int, compactions: Int) -> Bool {
        chapters >= 2 || compactions > 0
    }

    public var current: ChapterLine? { lines.last }

    /// Where the panel opens when nothing was asked for: on the current chapter, or on the latest
    /// compaction when there are no chapters to tell.
    public var focusIndex: Int? {
        if lines.count >= 2, let index = entries.lastIndex(where: { $0.isCurrent }) { return index }
        return entries.indices.last
    }

    /// The facts row's words for a conversation, counted without reading it: the chapters when
    /// there is more than one, else the compactions, else nothing.
    public static func fact(chapters: Int, compactions: Int) -> String? {
        if chapters >= 2 { return Localized.text("%d chapters", chapters) }
        if compactions > 0 { return compactionCount(compactions) }
        return nil
    }

    /// Reads the chapters, and the compactions `compactions` found between them. `turns` is how
    /// many messages the person has sent, when the caller knows it, so the current chapter's span
    /// can be counted; without it the current chapter reads "From turn n".
    public static func read(
        _ chapters: [ConversationChapter], compactions marks: [CompactionMark] = [],
        turns: Int? = nil, now: Date = Date()
    ) -> ChapterReading {
        let shownChapters = chapters.count >= 2 || marks.isEmpty ? chapters : []
        let count = shownChapters.count
        var lines: [ChapterLine] = []
        lines.reserveCapacity(count)
        for (index, chapter) in shownChapters.enumerated() {
            let next = index + 1 < count ? shownChapters[index + 1] : nil
            let isCurrent = next == nil
            let span = Self.span(chapter, next: next, turns: turns, now: now)
            let note = Self.note(for: chapter.namedBy)
            var spoken = Localized.text("Chapter %d of %d, %@", index + 1, count, chapter.title)
            if isCurrent { spoken += ", " + Localized.text("current") }
            spoken += ". " + span
            if let note { spoken += ". " + note }
            if let gist = chapter.gist { spoken += ". " + gist }
            lines.append(
                ChapterLine(
                    id: "chapter:\(chapter.turn):\(chapter.messageID ?? "")", kind: .chapter,
                    number: index + 1,
                    title: chapter.title, gist: chapter.gist, span: span, note: note,
                    anchorID: chapter.messageID, isCurrent: isCurrent, spoken: spoken))
        }
        let compacted = Self.compactionLines(marks, now: now)
        let compactions = compacted.map(\.line)
        let entries = Self.interleave(lines, shownChapters, compacted)
        let began = [shownChapters.first?.startedAt, marks.first?.at].compactMap { $0 }.min()
        let since = began.map { MessageHover.stamp($0, now: now) }
        let fact = Self.fact(chapters: count, compactions: marks.count) ?? Localized.text("%d chapters", count)
        var counts: [String] = []
        if count >= 2 { counts.append(Localized.text("%d chapters", count)) }
        if !marks.isEmpty { counts.append(Self.compactionCount(marks.count)) }
        let header: String
        if marks.isEmpty {
            header = since.map { Localized.text("%d chapters · since %@", count, $0) } ?? fact
        } else {
            if let since { counts.append(Localized.text("since %@", since)) }
            header = counts.joined(separator: " · ")
        }
        return ChapterReading(
            lines: lines, compactions: compactions, entries: entries,
            title: count >= 2 || marks.isEmpty
                ? Localized.text("Chapters") : Localized.text("Compactions"),
            header: header, fact: fact,
            strip: Self.strip(shownChapters, turns: turns))
    }

    static func compactionCount(_ count: Int) -> String {
        count == 1 ? Localized.text("1 compaction") : Localized.text("%d compactions", count)
    }

    /// One line for every stretch of work that was compacted: a turn of many hours compacts every
    /// twenty minutes, and a line for each was the same words fifty times over. The line says how
    /// many there were and what the last one traded, which is what the agent went on from, and a
    /// jump goes there.
    private static func compactionLines(_ marks: [CompactionMark], now: Date)
        -> [(line: ChapterLine, at: Date)]
    {
        var turns: [Range<Int>] = []
        for index in marks.indices {
            if let turn = turns.last, marks[turn.lowerBound].promptID == marks[index].promptID {
                turns[turns.count - 1] = turn.lowerBound..<index + 1
            } else {
                turns.append(index..<index + 1)
            }
        }
        return turns.map { turn in
            guard turn.count > 1 else { return (single(turn.lowerBound, of: marks, now: now), marks[turn.lowerBound].at) }
            return (several(turn, of: marks, now: now), marks[turn.upperBound - 1].at)
        }
    }

    private static func several(_ turn: Range<Int>, of marks: [CompactionMark], now: Date) -> ChapterLine {
        let first = marks[turn.lowerBound]
        let last = marks[turn.upperBound - 1]
        let title = Localized.text("Context compacted %lld times", turn.count)
        var facts: [String] = []
        if let before = last.compaction.tokensBefore, let after = last.compaction.tokensAfter {
            facts.append(
                Localized.text("last %@ → %@ tokens", StatusFacts.tokens(before), StatusFacts.tokens(after)))
        }
        facts.append(times(from: first.at, to: last.at, now: now))
        let span = facts.joined(separator: " · ")
        return ChapterLine(
            id: "compaction:\(first.messageID):\(turn.lowerBound)", kind: .compaction, number: turn.upperBound,
            title: title, gist: nil, span: span, note: nil, anchorID: last.messageID, isCurrent: false,
            spoken: title + ". " + span)
    }

    private static func single(_ index: Int, of marks: [CompactionMark], now: Date) -> ChapterLine {
        let mark = marks[index]
        let story = CompactionStory.done(mark.compaction)
        var trade: [String] = []
        if let before = mark.compaction.tokensBefore, let after = mark.compaction.tokensAfter {
            trade.append(
                Localized.text(
                    "%@ → %@ tokens", StatusFacts.tokens(before), StatusFacts.tokens(after)))
        } else if let after = mark.compaction.tokensAfter {
            trade.append(Localized.text("%@ tokens in context", StatusFacts.tokens(after)))
        }
        trade.append(MessageHover.stamp(mark.at, now: now))
        let span = trade.joined(separator: " · ")
        let spoken = Localized.text("Compaction %d of %d, %@", index + 1, marks.count, story.title)
            + ". " + span
        return ChapterLine(
            id: "compaction:\(mark.messageID):\(index)", kind: .compaction, number: index + 1,
            title: story.title, gist: nil, span: span, note: nil, anchorID: mark.messageID,
            isCurrent: false, spoken: spoken)
    }

    /// The chapters and compactions in the order they happened: a compaction goes after every
    /// chapter that began before it or at the same moment.
    private static func interleave(
        _ lines: [ChapterLine], _ chapters: [ConversationChapter],
        _ compactions: [(line: ChapterLine, at: Date)]
    ) -> [ChapterLine] {
        var entries: [ChapterLine] = []
        entries.reserveCapacity(lines.count + compactions.count)
        var next = 0
        for (index, line) in lines.enumerated() {
            while next < compactions.count, compactions[next].at < chapters[index].startedAt {
                entries.append(compactions[next].line)
                next += 1
            }
            entries.append(line)
        }
        entries.append(contentsOf: compactions[next...].map(\.line))
        return entries
    }

    /// Where the transcript draws a heading, keyed by the message it goes above. Only when there
    /// is more than one chapter, and never above a first chapter whose name was kept from before
    /// chapters were: that name may say what the conversation became rather than how it began.
    public static func headings(_ chapters: [ConversationChapter], now: Date = Date())
        -> [String: ChapterHeading]
    {
        guard chapters.count >= 2 else { return [:] }
        var result: [String: ChapterHeading] = [:]
        for (index, chapter) in chapters.enumerated() {
            guard let anchor = chapter.messageID else { continue }
            if index == 0, chapter.namedBy == .kept { continue }
            let label = Localized.text("Chapter %d", index + 1)
            let time = MessageHover.stamp(chapter.startedAt, now: now)
            result[anchor] = ChapterHeading(
                number: index + 1, title: chapter.title, label: label, time: time,
                spoken: Localized.text("Chapter %d: %@", index + 1, chapter.title))
        }
        return result
    }

    /// The panel's row for the chapter a heading belongs to, so pressing a heading can open the
    /// panel on it.
    public func line(for anchorID: String) -> ChapterLine? {
        lines.first { $0.anchorID == anchorID }
    }

    private static func span(
        _ chapter: ConversationChapter, next: ConversationChapter?, turns: Int?, now: Date
    ) -> String {
        let start = MessageHover.stamp(chapter.startedAt, now: now)
        guard let next else {
            let last = turns.map { max($0, chapter.turn) }
            let messages: String
            if let last, last > chapter.turn {
                messages = Localized.text("Turns %d–%d", chapter.turn, last)
            } else if last == chapter.turn {
                messages = Localized.text("Turn %d", chapter.turn)
            } else {
                messages = Localized.text("From turn %d", chapter.turn)
            }
            return messages + " · " + Localized.text("since %@", start)
        }
        let lastTurn = max(chapter.turn, next.turn - 1)
        let messages = lastTurn > chapter.turn
            ? Localized.text("Turns %d–%d", chapter.turn, lastTurn)
            : Localized.text("Turn %d", chapter.turn)
        return messages + " · " + times(from: chapter.startedAt, to: next.startedAt, now: now)
    }

    /// "15:15–16:02", with the day on whichever end needs it, or one time when both read the same.
    private static func times(from start: Date, to end: Date, now: Date) -> String {
        let began = MessageHover.stamp(start, now: now)
        guard MessageHover.stamp(end, now: now) != began else { return began }
        let ended = Calendar.current.isDate(start, inSameDayAs: end)
            ? end.formatted(date: .omitted, time: .shortened) : MessageHover.stamp(end, now: now)
        return began + "–" + ended
    }

    private static func note(for namer: ConversationChapter.Namer) -> String? {
        switch namer {
        case .model, .prompt: return nil
        case .person: return Localized.text("Named by you")
        case .agent: return Localized.text("Named by the agent")
        case .schedule: return Localized.text("Named by its schedule")
        case .fork: return Localized.text("Named when it was forked")
        case .kept: return Localized.text("Earlier names not kept")
        }
    }

    private static func strip(_ chapters: [ConversationChapter], turns: Int?) -> [ChapterStripPiece]? {
        guard chapters.count >= 2, chapters.count <= stripLimit else { return nil }
        let lastTurn = max(turns ?? 0, chapters.last?.turn ?? 1)
        let sizes = chapters.enumerated().map { index, chapter -> Double in
            let end = index + 1 < chapters.count ? chapters[index + 1].turn : lastTurn + 1
            return Double(max(1, end - chapter.turn))
        }
        let shares = floored(sizes)
        return shares.enumerated().map { index, share in
            ChapterStripPiece(
                number: index + 1, share: share, isCurrent: index == chapters.count - 1)
        }
    }

    /// Shares of the whole in proportion to `sizes`, none below ``stripFloor``: a piece that would
    /// fall under it is pinned there and the rest share what is left in proportion, until nothing
    /// more falls under. Always possible, because ``stripLimit`` pieces at the floor take less than
    /// half the strip.
    static func floored(_ sizes: [Double]) -> [Double] {
        var pinned = Set<Int>()
        var shares = sizes
        while true {
            let free = sizes.indices.filter { !pinned.contains($0) }
            let freeTotal = free.reduce(0) { $0 + sizes[$1] }
            let room = 1 - Double(pinned.count) * stripFloor
            var fell = false
            for index in free {
                shares[index] = freeTotal > 0 ? sizes[index] / freeTotal * room : room / Double(free.count)
                if shares[index] < stripFloor {
                    pinned.insert(index)
                    fell = true
                }
            }
            for index in pinned { shares[index] = stripFloor }
            if !fell { return shares }
        }
    }
}
