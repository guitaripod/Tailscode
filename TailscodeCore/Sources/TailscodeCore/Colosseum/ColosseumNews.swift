import CodingAgentKit
import Foundation

/// What a client keeps between two readings of the tower: the board and the hour as they last came,
/// the wall that was read from them, and what came of the person's own answers.
public struct ColosseumNews: Sendable {
    public var board = AgentBoard.empty
    public var hour: AgentHour?
    public private(set) var answers = ColosseumAnswers()
    /// Whether any machine has said anything yet. Until one has, nothing is known to be quiet.
    public var isHeard = true
    /// Says a command no rule could read in plain words, for whoever keeps a model that can; nil
    /// while it has none for that one. It is told the command and the id of the machine it runs on.
    public var says: (@Sendable (_ command: String, _ machine: String) -> String?)?
    public private(set) var wall = AgentWall.empty
    private var hasRead = false

    public init() {}

    /// Reads the wall as it is `now` and answers who has begun to wait for the person since the last
    /// time; nobody has on the first reading.
    @discardableResult
    public mutating func read(now: Date) -> [WallTile] {
        let was = hasRead ? wall : nil
        wall = board.isEmpty && !isHeard ? .unheard(now: now) : AgentWall.read(board: board, hour: hour, now: now, previous: was)
        hasRead = true
        if let says { wall.reword(says) }
        answers.settle(wall, now: now)
        guard let was else { return [] }
        let asked = Dictionary(was.tiles.compactMap { tile in tile.ask.map { (tile.id, $0.id) } }, uniquingKeysWith: { first, _ in first })
        return wall.tiles.filter { tile in tile.state.isNeedsYou && tile.ask.map { asked[tile.id] != $0.id } ?? false }
    }

    /// Says what came of the person's answer to `ask`, unless its agent has asked something else since.
    /// Why one could not be given is said whatever the agent asks now.
    public mutating func say(_ answer: ColosseumAnswer?, for agent: String, ask: String?, now: Date) {
        let asked = tile(agent)?.ask?.id
        if case .failed = answer { return answers.say(answer, for: agent, ask: asked, now: now) }
        guard asked == nil || asked == ask else { return }
        answers.say(answer, for: agent, ask: ask, now: now)
    }

    public func tile(_ id: String) -> WallTile? { wall.tiles.first { $0.id == id } }

    /// The chat a control of the stands leads to: one that is running beside the others, or one that
    /// has come back.
    public func session(_ id: String) -> String? {
        tile(id)?.sessionID ?? board.row(id)?.sessionID ?? board.finish(id)?.sessionID
    }
}

extension AgentWall {
    mutating func reword(_ says: (_ command: String, _ machine: String) -> String?) {
        for (index, tile) in tiles.enumerated() {
            if let said = tile.rewritable.flatMap({ says($0, tile.profileID) }) { tiles[index].words = said }
        }
    }

    /// The wall before any machine has answered: nothing is running as far as anybody knows, and
    /// that is not the same as all being quiet.
    static func unheard(now: Date) -> AgentWall {
        AgentWall(
            mood: .calm, headline: Localized.text("Connecting…"), watchLine: "", tiles: [], listed: [], listedOverflow: 0,
            recent: [], calm: nil, watched: 0, running: 0, subagents: 0, at: now)
    }
}

extension AgentWall {
    /// The wall with no more than `most` agents on it, for a window too small for all of them: whoever waits for the
    /// person first, then whoever is at work, then the rest, and among equals whoever has a place in `seats` already,
    /// so nobody makes way for one there is no more to see of.
    func glimpsed(most: Int, staying seats: ColosseumSeats) -> AgentWall {
        guard tiles.count > most else { return self }
        func rank(_ tile: WallTile) -> Int {
            let first: Int
            switch tile.state {
            case .needsYou: first = 0
            case .working, .thinking, .retrying: first = 2
            case .background, .quiet: first = 4
            case .finished, .away: first = 6
            }
            return first + (seats.slot(of: tile.id) == nil ? 1 : 0)
        }
        let kept = Set(tiles.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.prefix(most).map(\.element.id))
        var wall = self
        wall.tiles = tiles.filter { kept.contains($0.id) }
        return wall
    }
}
