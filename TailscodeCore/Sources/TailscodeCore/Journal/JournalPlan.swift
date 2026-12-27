import Foundation

/// Which chats of a page get a sentence, and in what order they are written: the top story first,
/// so the headline is there within a couple of seconds, then the three the sentence under it is
/// made of, then the rest down the page.
public struct JournalPlan: Sendable, Equatable {
    /// The most lines a page is given. Past this it is a list again, and a list is what the chats
    /// beside it are for.
    static let lines = 12
    static let perChapter = 4
    static let talks = 3
    static let ledeLines = 3

    public let lead: JournalPage.Piece?
    /// The next three, from as many projects as there are.
    public let seconds: [JournalPage.Piece]
    public let rest: [JournalPage.Piece]

    public init(_ page: JournalPage) {
        let ranked = page.ranked
        let lead = ranked.first ?? page.talks.first
        self.lead = lead
        var chosen: [JournalPage.Piece] = []
        let told = JournalBoard.told(page)
        for chapter in page.chapters.prefix(told.chapters) {
            chosen += chapter.pieces.prefix(min(Self.perChapter, told.rows))
        }
        chosen = Array(chosen.sorted { JournalPage.outranks($0, $1) }.prefix(Self.lines - Self.talks))
        chosen += page.talks.prefix(Self.talks)
        let others = chosen.filter { $0.id != lead?.id }
        var seconds: [JournalPage.Piece] = []
        var projects = Set([lead?.project])
        for piece in others where seconds.count < Self.ledeLines && projects.insert(piece.project).inserted {
            seconds.append(piece)
        }
        for piece in others where seconds.count < Self.ledeLines && !seconds.contains(where: { $0.id == piece.id }) {
            seconds.append(piece)
        }
        self.seconds = seconds.sorted { JournalPage.outranks($0, $1) }
        let taken = Set(seconds.map(\.id))
        let order = Dictionary(
            page.pieces.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        rest = others.filter { !taken.contains($0.id) }.sorted { order[$0.id, default: 0] < order[$1.id, default: 0] }
    }

    /// Every chat that gets a sentence, in the order they are written.
    var pieces: [JournalPage.Piece] { (lead.map { [$0] } ?? []) + seconds + rest }
    public var ids: Set<String> { Set(pieces.map(\.id)) }

    /// Whether a piece needs the model at all: one change says itself better than a sentence about
    /// it would.
    static func isAsked(_ piece: JournalPage.Piece) -> Bool { piece.changes.count != 1 }
}
