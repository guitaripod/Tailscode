import Foundation

/// Car mode's memory of the drive: which asks and endings it has already said, which asks the driver left until they
/// park, and which chat it spoke of last, which is the chat a reply, "read it" or "stop it" is about. It reads boards
/// and hands back only what is new, so a board published every second says each thing once. Toolkit-free and not on
/// the main actor, so the phone's car mode and a CarPlay scene can each hold one.
public struct CarDesk: Sendable {
    public enum Event: Sendable, Equatable {
        case ask(AgentAskCard)
        case finished([AgentFinish])
    }

    /// The chat a line was last about.
    public struct Subject: Sendable, Equatable {
        public let key: String
        public let profileID: String
        public let sessionID: String
        public let title: String
        public let machine: String
        public var finish: AgentFinish?
    }

    private var primed = false
    private var spokenAsks: Set<String> = []
    private var knownEndings: Set<String> = []
    public private(set) var waited: Set<String> = []
    public private(set) var doneSince = 0
    public private(set) var subject: Subject?
    public private(set) var lastFinishes: [AgentFinish] = []

    public init() {}

    /// What is new on `board`: asks not yet said, which come first, then the endings since the last board. The first
    /// board a drive sees says the asks already waiting and takes the endings before it as already known.
    public mutating func hear(_ board: AgentBoard) -> [Event] {
        var events: [Event] = []
        let live = Set(board.needsYou.map(\.ask.id))
        spokenAsks.formIntersection(live)
        waited.formIntersection(live)
        for card in board.needsYou where !spokenAsks.contains(card.ask.id) && !waited.contains(card.ask.id) {
            spokenAsks.insert(card.ask.id)
            events.append(.ask(card))
        }
        let endings = board.finished.filter { !knownEndings.contains(Self.mark($0)) }
        endings.forEach { knownEndings.insert(Self.mark($0)) }
        if primed, !endings.isEmpty {
            let fresh = endings.sorted { $0.endedAt < $1.endedAt }
            doneSince += fresh.filter { $0.outcome != .failed }.count
            events.append(.finished(fresh))
        }
        primed = true
        return events
    }

    /// The ask the screen puts in front of the driver: the first one waiting that was not left until they park.
    public func current(in board: AgentBoard) -> AgentAskCard? {
        board.needsYou.first { !waited.contains($0.ask.id) }
    }

    /// Leaves an ask until the car is parked: it is not said again or put on screen while moving.
    public mutating func wait(_ card: AgentAskCard) {
        waited.insert(card.ask.id)
    }

    /// The car is parked: what was left for this moment comes back.
    public mutating func parked() -> [String] {
        let back = Array(waited)
        waited.removeAll()
        spokenAsks.subtract(back)
        return back
    }

    /// Notes which chat the line just said was about.
    public mutating func spoke(of event: Event) {
        switch event {
        case .ask(let card):
            subject = Subject(
                key: card.id, profileID: card.profileID, sessionID: card.sessionID, title: card.title,
                machine: card.machine, finish: nil)
        case .finished(let finishes):
            lastFinishes = finishes
            guard let last = finishes.last else { return }
            subject = Subject(
                key: last.id, profileID: last.profileID, sessionID: last.sessionID, title: last.title,
                machine: last.machine, finish: last)
        }
    }

    private static func mark(_ finish: AgentFinish) -> String {
        "\(finish.id)@\(finish.endedAt.timeIntervalSinceReferenceDate)"
    }
}

/// The three counts the moving screen shows, each one fact read in a glance, always in the same place.
public struct CarFace: Sendable, Equatable {
    public enum Tone: Sendable, Equatable {
        case needsYou
        case working
        case done
    }

    public struct Tile: Sendable, Equatable {
        public let tone: Tone
        public let count: Int
        public let text: String
    }

    public let tiles: [Tile]

    public static func read(_ board: AgentBoard, doneSince: Int) -> CarFace {
        let waiting = board.needsYou.count
        let working = board.working.count + board.background.count
        return CarFace(tiles: [
            Tile(
                tone: .needsYou, count: waiting,
                text: waiting == 0
                    ? Localized.text("No one waiting")
                    : waiting == 1 ? Localized.text("1 needs you") : Localized.text("%lld need you", waiting)),
            Tile(
                tone: .working, count: working,
                text: working == 0 ? Localized.text("None working") : Localized.text("%lld working", working)),
            Tile(
                tone: .done, count: doneSince,
                text: doneSince == 0 ? Localized.text("None done yet") : Localized.text("%lld done", doneSince)),
        ])
    }

    /// The whole face in one sentence, for VoiceOver.
    public var spoken: String {
        tiles.map(\.text).joined(separator: ", ")
    }
}
