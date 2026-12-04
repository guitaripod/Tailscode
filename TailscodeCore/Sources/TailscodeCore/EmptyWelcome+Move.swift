import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// The empty window of a person whose only saved servers are former ones. They are no stranger:
/// their chats are one move away, so the move to one server stands where the welcome would, drawn
/// by the same view and never beside a second copy of itself.
extension EmptyWelcome {
    /// Whether the app connects nothing of the person's own while a saved server waits for the
    /// move to one server.
    public static func waitsForTheMove(
        connected: [ConnectionProfile], saved: [ConnectionProfile]
    ) -> Bool {
        holdsNoRealServer(connected) && saved.contains(where: AgentChatsGate.isAgentsOwn)
    }

    /// The offer the empty window stands on: a move under way or just failed first, then the
    /// first one offered, as `MachineNews` reads the same board.
    public static func standingOffer(_ board: BridgeMoveBoard) -> BridgeMoveOffer? {
        board.offers.first { $0.phase != .offered } ?? board.offers.first
    }

    public static func moving(_ board: BridgeMoveBoard) -> EmptyWelcome? {
        standingOffer(board).map(make(moving:))
    }

    /// The move's own words in the welcome's shape: its title and sentence, the three agents the
    /// one server runs, the machine with the line to run there where the person has to run one,
    /// and the move's answer. A machine the person runs a line on is also offered the paste of
    /// the link it prints.
    public static func make(moving offer: BridgeMoveOffer) -> EmptyWelcome {
        let news = MachineNews(offer)
        let move = news.primary.map { Action(intent: .move, title: $0, help: news.detail) }
        let runsOnTheMachine = offer.way == .command || offer.way == .link
        let paste = runsOnTheMachine && !offer.isRunning ? pasteLink : nil
        let copy = news.command.map {
            Action(intent: .copyCommand, title: Localized.text("Copy command"), help: $0)
        }
        return EmptyWelcome(
            title: news.title, detail: news.detail,
            agents: offer.phase == .offered ? FirstRunPlan.agentMarks : [],
            step: Step(
                title: offer.machine, detail: BridgeMoveReading.formerLine, fix: copy,
                command: news.command),
            primary: move ?? paste,
            secondary: move == nil ? [] : [paste].compactMap { $0 },
            moving: offer)
    }

    /// What the chat list says in place of "no servers yet" while a server waits for the move.
    public static func sidebarLine(moving board: BridgeMoveBoard) -> String? {
        standingOffer(board).map(BridgeMoveReading.title)
    }
}

extension MachineNews {
    /// Whether the news is an offer that cannot be put off, because the server it is about is
    /// all the app has: closing it without an answer does not put it away, and an empty window
    /// draws it as its welcome.
    public var staysUntilAnswered: Bool {
        if case .offer(let offer) = subject { return !offer.canWait }
        return false
    }
}
