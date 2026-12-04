import CodingAgentKit
import Foundation

/// The one thing a client says about a machine without being asked, and what it offers to do
/// about it: a machine it can move to one server, a machine it just moved, or agents a machine
/// has that nobody was told about. One at a time, the most pressing first, drawn the same on
/// every client: a title, a sentence, a command where the person has to run one, and at most two
/// answers.
public struct MachineNews: Sendable, Equatable {
    public enum Subject: Sendable, Equatable {
        case offer(BridgeMoveOffer)
        case moved(BridgeMoveNotice)
        case agents(profileID: String, agents: [MachineAgent])
    }

    public var subject: Subject
    public var title: String
    public var detail: String
    /// A line the person runs on the machine themselves, drawn to be copied.
    public var command: String?
    public var primary: String?
    public var secondary: String?
    /// Work is under way and there is nothing to press.
    public var isBusy: Bool
    /// An SF Symbol; a client without them draws its own mark for the subject.
    public var symbol: String

    /// What to say now. A move under way or just failed comes first because the person is in the
    /// middle of it, then a move made, then one offered, then found agents.
    public static func first(
        board: BridgeMoveBoard, agents: [(profileID: String, machine: String, agents: [MachineAgent])] = []
    ) -> MachineNews? {
        if let offer = board.offers.first(where: { $0.phase != .offered }) { return MachineNews(offer) }
        if let notice = board.notices.first { return MachineNews(notice) }
        if let offer = board.offers.first { return MachineNews(offer) }
        guard let found = agents.first(where: { !$0.agents.isEmpty }),
            let words = MachineAgentReading.news([(found.machine, found.agents)])
        else { return nil }
        return MachineNews(
            subject: .agents(profileID: found.profileID, agents: found.agents), title: words.title,
            detail: words.detail, command: nil, primary: MachineAgentReading.addLabel(found.agents.count),
            secondary: BridgeMoveReading.later, isBusy: false, symbol: "person.2.badge.plus")
    }

    init(_ offer: BridgeMoveOffer) {
        self.init(
            subject: .offer(offer), title: BridgeMoveReading.title(offer),
            detail: BridgeMoveReading.detail(offer),
            command: offer.phase == .offered ? BridgeMoveReading.command(offer) : nil,
            primary: BridgeMoveReading.primary(offer),
            secondary: offer.isRunning || !offer.canWait ? nil : BridgeMoveReading.later,
            isBusy: offer.isRunning,
            symbol: "arrow.triangle.merge")
    }

    init(_ notice: BridgeMoveNotice) {
        self.init(
            subject: .moved(notice), title: BridgeMoveReading.title(notice),
            detail: BridgeMoveReading.detail(notice), command: nil, primary: Localized.text("OK"),
            secondary: nil, isBusy: false, symbol: "checkmark.circle")
    }

    init(
        subject: Subject, title: String, detail: String, command: String?, primary: String?,
        secondary: String?, isBusy: Bool, symbol: String
    ) {
        self.subject = subject
        self.title = title
        self.detail = detail
        self.command = command
        self.primary = primary
        self.secondary = secondary
        self.isBusy = isBusy
        self.symbol = symbol
    }
}

extension MachineAgentReading {
    /// What the press that adds found agents is called, by how many it adds.
    public static func addLabel(_ count: Int) -> String {
        switch count {
        case ...1: return Localized.text("Add")
        case 2: return Localized.text("Add both")
        default: return Localized.text("Add them")
        }
    }
}
