import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// The one screen a person with a former server meets on the first launch after the app stopped
/// talking to `opencode serve` and omp-bridge: what changed and why it is better, every machine
/// that is moving with where it has got to, and one press for everything that needs one. It is
/// the move's board (``BridgeMoveBoard``) read whole instead of one card at a time, so every
/// client draws the same rows, the same words and the same two answers.
public struct MovingDay: Sendable, Equatable {
    /// One thing the change brings, for the three lines under the title.
    public struct Point: Sendable, Equatable, Identifiable {
        public var id: String { title }
        /// An SF Symbol; a client without them draws its own mark by position.
        public var symbol: String
        public var title: String
        public var detail: String
    }

    public enum State: String, Sendable, Equatable {
        /// The first look at the machine has not ended.
        case looking
        case moved
        /// One press moves it: the app installs or updates the server itself.
        case ready
        case running
        /// The person runs a line on the machine themselves.
        case manual
        case failed
        /// Nothing needs pressing: the machine is away or busy and moves by itself, or its
        /// server is not ready for the agent.
        case waiting
    }

    public enum Act: Sendable, Equatable {
        /// The row's own answer to the move (`BridgeMoveDesk.take`).
        case take
        case copyCommand
        case pasteLink
    }

    public struct RowAction: Sendable, Equatable, Identifiable {
        public var id: String { title }
        public var act: Act
        public var title: String
    }

    /// One saved server of an agent's own, by the machine it is on.
    public struct Row: Sendable, Equatable, Identifiable {
        public var id: String
        public var machine: String
        public var agent: AgentType
        public var state: State
        public var line: String
        /// A line the person runs on the machine, drawn to be copied.
        public var command: String?
        public var actions: [RowAction]
        /// The offer behind the row, for a client that hands a press to the move's desk.
        public var offer: BridgeMoveOffer?

        /// The machine and the agent as one label: "Studio · opencode".
        public var title: String { "\(machine) · \(ServerLabel.agent(agent))" }

        /// An SF Symbol for the state; a spinner stands for `looking` and `running`.
        public var symbol: String {
            switch state {
            case .looking, .running: return "arrow.triangle.2.circlepath"
            case .moved: return "checkmark.circle.fill"
            case .ready: return "arrow.triangle.merge"
            case .manual: return "terminal"
            case .failed: return "exclamationmark.triangle.fill"
            case .waiting: return "moon.zzz"
            }
        }

        public var isBusy: Bool { state == .looking || state == .running }
    }

    public enum Answer: Sendable, Equatable {
        /// Every row a press can move, one machine after another.
        case moveEverything
        /// Close the screen: everything moved, or what is left needs no press here.
        case finish
        /// Close it with moves still to make; the cards on Home carry them from here.
        case later
    }

    public struct Button: Sendable, Equatable {
        public var answer: Answer
        public var title: String
    }

    public var title: String
    public var lead: String
    public var points: [Point]
    public var rows: [Row]
    public var primary: Button?
    public var secondary: Button?
    /// Said under the answers when the screen can be closed with machines still to move.
    public var footnote: String?
    /// What stands where the first answer was while a move is under way.
    public var working: String?

    public var isDone: Bool { !rows.isEmpty && rows.allSatisfy { $0.state == .moved } }
    public var isBusy: Bool { rows.contains { $0.state == .running } }

    /// The day as the board has it now.
    ///
    /// - Parameters:
    /// - Parameter servers: every saved server. A former one the board says nothing about is
    ///   still being looked at, unless it rests: a pass ends with a word about each of the others.
    public static func make(servers: [BridgeMoveEnvironment.Server], board: BridgeMoveBoard) -> MovingDay {
        var rows = board.notices.map(row(moved:))
        rows += (board.offers + board.putOff).map(row(offering:))
        rows += board.stalled.map(row(stalled:))
        let said = Set(rows.map(\.id))
        for server in servers
        where AgentChatsGate.isAgentsOwn(server.profile) && !server.resting && !said.contains(server.profile.id) {
            rows.append(
                Row(
                    id: server.profile.id, machine: server.profile.name, agent: server.profile.backend,
                    state: .looking, line: Localized.text("Looking at the machine"), command: nil,
                    actions: [], offer: nil))
        }
        rows.sort { ($0.machine.lowercased(), $0.agent.rawValue, $0.id) < ($1.machine.lowercased(), $1.agent.rawValue, $1.id) }
        var day = MovingDay(
            title: Localized.text("One server for all your agents"),
            lead: Localized.text(
                "Claude Code, opencode and Oh My Pi now run through one server on each machine. Your chats, pins and drafts come along."),
            points: points, rows: rows, primary: nil, secondary: nil, footnote: nil, working: nil)
        day.answer()
        return day
    }

    /// The two answers under the rows, decided from the rows alone: a move under way has none,
    /// rows a press can move get the one press and a way to put it off, and a screen with
    /// nothing left to press closes.
    private mutating func answer() {
        let later = Button(answer: .later, title: BridgeMoveReading.later)
        if isBusy {
            working = Localized.text("Moving your chats")
            return
        }
        if isDone {
            title = Localized.text("Everything moved")
            lead = Localized.text(
                "All your chats are on one server now, with their pins and drafts. There is nothing else to do.")
            primary = Button(answer: .finish, title: Localized.text("Continue"))
            return
        }
        let pressable = rows.filter(\.isPressable)
        if !pressable.isEmpty {
            let onlyRetries = pressable.allSatisfy { $0.state == .failed }
            let title =
                onlyRetries
                ? Localized.text("Try again")
                : pressable.count == 1 ? Localized.text("Move") : Localized.text("Move everything")
            primary = Button(answer: .moveEverything, title: title)
            secondary = later
        } else if rows.contains(where: { $0.state == .looking }) {
            secondary = later
        } else {
            primary = Button(answer: .finish, title: Localized.text("Continue"))
            footnote = Localized.text(
                "The rest moves by itself as soon as its machine is ready. You can check on it in Settings.")
        }
    }

    static var points: [Point] {
        [
            Point(
                symbol: "shippingbox", title: Localized.text("One install on each machine"),
                detail: Localized.text("One server and one password, whichever agents the machine runs.")),
            Point(
                symbol: "rectangle.stack", title: Localized.text("All three agents in one list"),
                detail: Localized.text(
                    "Chats with Claude Code, opencode and Oh My Pi sit side by side, and a new chat picks its agent.")),
            Point(
                symbol: "sparkles", title: Localized.text("Everything, for every agent"),
                detail: Localized.text(
                    "Schedules, notifications, Live Activities, the shared queue and read marks reach opencode and Oh My Pi chats too.")),
        ]
    }

    private static func row(moved notice: BridgeMoveNotice) -> Row {
        Row(
            id: notice.from ?? "\(notice.id):\(notice.agent.rawValue)", machine: notice.machine,
            agent: notice.agent, state: .moved,
            line: BridgeMoveReading.moved(notice), command: nil,
            actions: [], offer: nil)
    }

    private static func row(stalled offer: BridgeMoveOffer) -> Row {
        Row(
            id: offer.id, machine: offer.machine, agent: offer.agent, state: .waiting,
            line: BridgeMoveReading.detail(offer), command: nil, actions: [], offer: offer)
    }

    private static func row(offering offer: BridgeMoveOffer) -> Row {
        let state: State
        var line = BridgeMoveReading.detail(offer)
        var actions: [RowAction] = []
        switch (offer.phase, offer.way) {
        case (.running, _):
            state = .running
        case (.failed, .command), (.failed, .link):
            state = .failed
            actions.append(RowAction(act: .take, title: Localized.text("Try again")))
        case (.failed, _):
            state = offer.movesByItself ? .waiting : .failed
        case (.offered, .terminal):
            state = .ready
            line = Localized.text("Ready to move. The app installs the one server there for you.")
        case (.offered, .update):
            state = .ready
            line = Localized.text("Ready to move. The app updates its server first.")
        case (.offered, .wait):
            state = .failed
        case (.offered, .command), (.offered, .link):
            state = .manual
            line =
                offer.way == .command
                ? Localized.text("Run this on the machine and open the link it prints.")
                : Localized.text("Its server is already there. Run this on the machine and open the link it prints.")
            actions.append(RowAction(act: .copyCommand, title: Localized.text("Copy command")))
            if let pressed = BridgeMoveReading.primary(offer) {
                actions.append(RowAction(act: .take, title: pressed))
            }
            actions.append(RowAction(act: .pasteLink, title: EmptyWelcome.pasteLink.title))
        }
        return Row(
            id: offer.id, machine: offer.machine, agent: offer.agent, state: state, line: line,
            command: offer.phase == .offered ? BridgeMoveReading.command(offer) : nil,
            actions: actions, offer: offer)
    }
}

extension MovingDay.Row {
    /// Whether the screen's one press moves the row: the app does the work itself.
    public var isPressable: Bool {
        (state == .ready || state == .failed) && offer?.isPressable == true
    }
}
