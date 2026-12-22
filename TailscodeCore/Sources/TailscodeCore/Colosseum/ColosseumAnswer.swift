import Foundation

/// What came of a press on one of the buttons of an agent that asks, for as long as its plate says so.
public enum ColosseumAnswer: Sendable, Equatable {
    /// Approve was pressed and let go of: it has to be held.
    case hint
    case sending(allow: Bool)
    case sent(allow: Bool)
    case failed(String)

    public var isBusy: Bool {
        if case .sending = self { return true }
        return false
    }

    /// How long it is said once nothing more is coming; nil for one that waits for an answer itself.
    var lasts: TimeInterval? {
        switch self {
        case .hint: return 1.8
        case .sending: return nil
        case .sent: return 8
        case .failed: return 5
        }
    }

    /// What the plate says in the buttons' place; nil while the buttons stand.
    var words: String? {
        switch self {
        case .hint: return nil
        case .sending(let allow): return allow ? Localized.text("Approving\u{2026}") : Localized.text("Denying\u{2026}")
        case .sent(let allow): return allow ? Localized.text("Approved") : Localized.text("Denied")
        case .failed(let why): return why
        }
    }

    var glyph: ColosseumGlyph {
        switch self {
        case .hint: return .needs
        case .sending: return .working
        case .sent(let allow): return allow ? .done : .stopped
        case .failed: return .failed
        }
    }
}

/// Every answer that is being said, each until its time is up or its agent no longer asks what it
/// answered.
public struct ColosseumAnswers: Sendable, Equatable {
    private struct Said: Sendable, Equatable {
        var answer: ColosseumAnswer
        var ask: String?
        var until: Date?
    }

    private var said: [String: Said] = [:]

    public init() {}

    public subscript(agent: String) -> ColosseumAnswer? { said[agent]?.answer }

    public var all: [String: ColosseumAnswer] { said.mapValues(\.answer) }

    /// Says what came of an answer to the request `ask`.
    public mutating func say(_ answer: ColosseumAnswer?, for agent: String, ask: String?, now: Date) {
        said[agent] = answer.map { Said(answer: $0, ask: ask, until: $0.lasts.map(now.addingTimeInterval)) }
    }

    /// Drops what has been said long enough, and what was said to an agent that has moved on.
    public mutating func settle(_ wall: AgentWall, now: Date) {
        let asks = Dictionary(wall.tiles.compactMap { tile in tile.ask.map { (tile.id, $0.id) } }, uniquingKeysWith: { first, _ in first })
        said = said.filter { agent, one in
            guard let asked = asks[agent] else { return one.answer.isBusy }
            return asked == one.ask && one.until.map { now < $0 } ?? true
        }
    }
}
