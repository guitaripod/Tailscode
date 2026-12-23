import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// What the move to one server needs a person for, and what it did without them: one offer for
/// each machine still reached through an agent's own server and no bridge, one notice for each
/// machine it moved. Every client draws the same board.
public struct BridgeMoveBoard: Sendable, Equatable {
    public var offers: [BridgeMoveOffer] = []
    /// Offers "Not now" was said to: said nowhere but in the server's own settings, where the
    /// move stays one press away.
    public var putOff: [BridgeMoveOffer] = []
    /// Moves that did not happen for a reason nothing here can press away, on machines the
    /// person is not waiting on because another saved server shows chats. No card says them:
    /// the moving day sheet and the server's own settings do.
    public var stalled: [BridgeMoveOffer] = []
    public var notices: [BridgeMoveNotice] = []

    public static let empty = BridgeMoveBoard()

    public var isEmpty: Bool { offers.isEmpty && notices.isEmpty }

    /// The offer about a saved server, whether or not it was put off or is said by a card.
    public func offer(for profileID: String) -> BridgeMoveOffer? {
        (offers + putOff + stalled).first { $0.id == profileID }
    }
}

/// A machine the app can move with one press, or with one command where the machine's server
/// lends no terminal.
public struct BridgeMoveOffer: Sendable, Equatable, Identifiable {
    public enum Way: Sendable, Equatable {
        /// The server the app already talks to lends a terminal, so the app runs the installer
        /// through it and reads the pairing link it prints.
        case terminal
        /// It lends none (opencode before 2): the person runs the command there themselves.
        case command
        /// A bridge already answers on the machine and wants a password this device does not
        /// hold: the person runs `pair` there and opens the link.
        case link
        /// The machine's saved bridge is too old to host the agent: the app updates it through
        /// its own update desk and moves once it answers again.
        case update
        /// A bridge is there and cannot take the chats yet (it is updating itself, it has not
        /// found the agent): nothing is run on the machine, the app only looks again. Never
        /// offered, always said as a move that did not happen with its reason.
        case wait
    }

    public enum Phase: Sendable, Equatable {
        case offered
        /// Under way, with the last lines the machine printed.
        case running(lines: [String])
        case failed(reason: String, lines: [String])
    }

    /// The saved server the offer is about.
    public var id: String
    public var machine: String
    public var agent: AgentType
    public var way: Way
    public var phase: Phase
    /// Whether "Not now" may put the offer away. It may while another saved server shows chats;
    /// where this machine is all there is, the offer is all the app has to show.
    public var canWait: Bool
    /// Why a look left the machine as it is, for a move that did not happen (`Way.wait`).
    public var wait: BridgeMove.Wait?

    public init(
        id: String, machine: String, agent: AgentType, way: Way, phase: Phase = .offered,
        canWait: Bool = true, wait: BridgeMove.Wait? = nil
    ) {
        self.id = id
        self.machine = machine
        self.agent = agent
        self.way = way
        self.phase = phase
        self.canWait = canWait
        self.wait = wait
    }

    /// Whether the move is only waiting on the machine and happens with nobody pressing or
    /// running anything: the machine is away, or busy until the work on it ends.
    public var movesByItself: Bool {
        guard case .failed = phase else { return false }
        return wait?.endsByItself == true
    }

    public var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    /// Whether a press alone carries the offer out, with nothing for the person to run: an
    /// install through the lent terminal, an update, another look, offered or tried before.
    public var isPressable: Bool {
        guard !isRunning else { return false }
        switch way {
        case .terminal, .update, .wait: return true
        case .command, .link: return false
        }
    }
}

/// A machine the app moved, said once.
public struct BridgeMoveNotice: Sendable, Equatable, Identifiable, Codable {
    /// The saved server the machine's chats are on now.
    public var id: String
    public var machine: String
    public var agent: AgentType
    /// The saved server the chats came from, nil in a notice kept from before it was written.
    public var from: String?
    /// Whether the machine turned the agent's own server off after the move. Nil until it has.
    public var retired: Bool?

    public init(id: String, machine: String, agent: AgentType, from: String? = nil, retired: Bool? = nil) {
        self.id = id
        self.machine = machine
        self.agent = agent
        self.from = from
        self.retired = retired
    }
}

/// A former server still to be turned off on its machine: the bridge its chats moved to could
/// not do it yet (an older bridge, a machine that did not answer), so it is asked again.
public struct BridgeMoveDebt: Sendable, Equatable, Codable {
    /// The saved bridge the chats are on.
    public var bridge: String
    /// The agent whose own server is still up, by the id the bridge hosts it under.
    public var agent: String
    /// The saved server the chats came from, which names the notice to complete.
    public var from: String?
    public var since: Date

    public init(bridge: String, agent: String, from: String? = nil, since: Date) {
        self.bridge = bridge
        self.agent = agent
        self.from = from
        self.since = since
    }
}

/// What the move remembers between launches.
public struct BridgeMoveMemory: Sendable, Equatable, Codable {
    /// When "Not now" was said to each offer.
    public var declined: [String: Date] = [:]
    public var notices: [BridgeMoveNotice] = []
    /// The former servers still to be turned off.
    public var owed: [BridgeMoveDebt] = []

    public init() {}

    private enum CodingKeys: String, CodingKey { case declined, notices, owed }

    /// What an earlier version saved has no debts in it and reads as none.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        declined = try container.decodeIfPresent([String: Date].self, forKey: .declined) ?? [:]
        notices = try container.decodeIfPresent([BridgeMoveNotice].self, forKey: .notices) ?? []
        owed = try container.decodeIfPresent([BridgeMoveDebt].self, forKey: .owed) ?? []
    }

    /// How long "Not now" keeps an offer away.
    static let declinedFor: TimeInterval = 14 * 24 * 3600
    /// How long a former server that could not be turned off is asked about again.
    static let owedFor: TimeInterval = 30 * 24 * 3600

    func isDeclined(_ id: String, now: Date) -> Bool {
        declined[id].map { now.timeIntervalSince($0) < Self.declinedFor } ?? false
    }
}

/// Where ``BridgeMoveMemory`` is kept.
public struct BridgeMoveMemoryStore: Sendable {
    public var load: @Sendable () -> BridgeMoveMemory
    public var save: @Sendable (BridgeMoveMemory) -> Void

    public init(
        load: @escaping @Sendable () -> BridgeMoveMemory,
        save: @escaping @Sendable (BridgeMoveMemory) -> Void
    ) {
        self.load = load
        self.save = save
    }

    public static let storageKey = "tailscode.bridgeMove"

    public static let device = BridgeMoveMemoryStore(
        load: {
            UserDefaults.standard.data(forKey: storageKey)
                .flatMap { try? JSONDecoder().decode(BridgeMoveMemory.self, from: $0) }
                ?? BridgeMoveMemory()
        },
        save: { memory in
            guard let data = try? JSONEncoder().encode(memory) else { return }
            UserDefaults.standard.set(data, forKey: storageKey)
        })
}

/// Every saved bridge is asked for the chats its hosted agents hold themselves.
///
/// A bridge lists opencode's and Oh My Pi's own chats to an app that says it shows them
/// (``ClientFeatures/agentSessions``), which every copy of this app does: no app lists a former
/// server's chats any more, so none is listed twice.
public enum AgentChatsGate {
    /// Tells each saved bridge what this app shows of it. Called before the first listing of a
    /// launch and after every change to the saved servers, and by the move itself.
    public static func declare(for profiles: [ConnectionProfile]) {
        let bridges = profiles.filter { !$0.isFormer && !$0.isLocalChats }
        ClientFeatures.declare([ClientFeatures.agentSessions], to: bridges.map(\.baseURL))
    }

    /// A saved server that is an agent's own (`opencode serve`, omp-bridge) and a real one: the
    /// demo's and a test seed's machines are scripted and never moved.
    static func isAgentsOwn(_ profile: ConnectionProfile) -> Bool {
        profile.isFormer && !isScripted(profile)
    }

    static func isScripted(_ profile: ConnectionProfile) -> Bool {
        profile.id.hasPrefix(DemoWorld.profilePrefix) || profile.id.hasPrefix("debug")
    }
}

/// The words of the move, the same on every client.
public enum BridgeMoveReading {
    public static func title(_ offer: BridgeMoveOffer) -> String {
        switch offer.phase {
        case .offered: return Localized.text("Move %@ to one server", offer.machine)
        case .running: return Localized.text("Moving %@ to one server", offer.machine)
        case .failed:
            return offer.movesByItself
                ? Localized.text("%@ will move by itself", offer.machine)
                : Localized.text("%@ was not moved", offer.machine)
        }
    }

    public static func detail(_ offer: BridgeMoveOffer) -> String {
        switch offer.phase {
        case .running(let lines):
            return lines.last ?? Localized.text("Starting on the machine")
        case .failed(let reason, _):
            return reason
        case .offered:
            break
        }
        switch offer.way {
        case .terminal:
            return Localized.text(
                "One server now runs Claude Code, opencode and Oh My Pi. Your chats, pins and drafts stay as they are.")
        case .command:
            return Localized.text(
                "One server now runs Claude Code, opencode and Oh My Pi. Run this on %@ and open the link it prints. Your chats, pins and drafts stay as they are.",
                offer.machine)
        case .link:
            return Localized.text(
                "%@ already runs the one server for Claude Code, opencode and Oh My Pi. Run this there and open the link it prints.",
                offer.machine)
        case .update:
            return Localized.text(
                "The server on %1$@ needs an update before it can run %2$@. Your chats, pins and drafts stay as they are.",
                offer.machine, ServerLabel.agent(offer.agent))
        case .wait:
            return formerLine
        }
    }

    /// What the person runs on the machine themselves, where the app cannot.
    public static func command(_ offer: BridgeMoveOffer) -> String? {
        switch offer.way {
        case .terminal: return nil
        case .command: return BridgeInstall.installCommand
        case .link: return BridgeMoveCommands.pair
        case .update, .wait: return nil
        }
    }

    public static func primary(_ offer: BridgeMoveOffer) -> String? {
        switch (offer.phase, offer.way) {
        case (.running, _): return nil
        case (.failed, _) where offer.movesByItself: return Localized.text("Check again")
        case (.failed, _), (.offered, .wait): return Localized.text("Try again")
        case (.offered, .terminal): return Localized.text("Move")
        case (.offered, .update): return Localized.text("Update and move")
        case (.offered, .command): return Localized.text("I ran it")
        case (.offered, .link): return nil
        }
    }

    public static var later: String { Localized.text("Not now") }

    /// Under a saved entry that still names a former server, wherever the saved servers are
    /// listed.
    public static var formerLine: String {
        Localized.text("Its chats show once it has moved to one server.")
    }

    /// Under a saved entry that still names a former server: why it has not moved where the
    /// move only waits on its machine, and what the move brings everywhere else.
    public static func savedLine(_ offer: BridgeMoveOffer?) -> String {
        guard let offer, offer.movesByItself else { return formerLine }
        return detail(offer)
    }

    public static func title(_ notice: BridgeMoveNotice) -> String {
        Localized.text("%@ is on one server now", notice.machine)
    }

    public static func detail(_ notice: BridgeMoveNotice) -> String {
        guard notice.retired == true else {
            return Localized.text(
                "%@ runs through it beside Claude Code and any other agent on the machine. Your chats, pins and drafts came along.",
                ServerLabel.agent(notice.agent))
        }
        return Localized.text(
            "%@ runs through it beside Claude Code and any other agent on the machine. Your chats, pins and drafts came along, and its old server is turned off.",
            ServerLabel.agent(notice.agent))
    }

    /// A moved machine as the moving day's row says it.
    public static func moved(_ notice: BridgeMoveNotice) -> String {
        notice.retired == true
            ? Localized.text("Moved. Its chats come through the one server now, and its old server is turned off.")
            : Localized.text("Moved. Its chats come through the one server now.")
    }

    static var noLink: String {
        Localized.text("The machine did not answer with a pairing link.")
    }

    static var timedOut: String {
        Localized.text("The machine took too long. Nothing was changed here.")
    }

    static var notAnswering: String {
        Localized.text("The new server did not start answering. Nothing was changed here.")
    }

    static func waiting(_ reason: BridgeMove.Wait, agent: AgentType) -> String {
        let name = ServerLabel.agent(agent)
        switch reason {
        case .unreachable: return notAnswering
        case .tooOld:
            return Localized.text(
                "The server on the machine needs an update before it can run %@. Its chats show here once it is updated.",
                name)
        case .agentNotFound:
            return Localized.text("The new server did not find %@ on the machine.", name)
        case .agentNotReady:
            return Localized.text("%@ is not ready on the new server yet.", name)
        case .otherChats:
            return Localized.text("The new server lists different %@ chats than the old one. Nothing was changed here.", name)
        case .notSaved:
            return Localized.text("The change could not be saved on this device.")
        case .away:
            return Localized.text("The machine is not answering right now. It moves by itself once it is back.")
        case .busy:
            return Localized.text(
                "The machine is busy with running chats. Its server updates as soon as they finish, and its chats show here after that. There is nothing to do.")
        }
    }
}

/// The lines the move types into a machine's terminal, and how it reads their answer.
public enum BridgeMoveCommands {
    /// Where an install keeps its program, and where one made before the server was renamed
    /// keeps it until it moves itself (`docs/one-bridge.md`): a machine has one or the other.
    static let binary = ".tailscode-server/bin/tailscode-server"
    static let formerBinary = ".claude-bridge/bin/claude-bridge"

    /// Prints the pairing link whichever of the two the machine has, short enough to type.
    public static let pair = "~/\(binary) pair || ~/\(formerBinary) pair"

    /// Installs the bridge where the machine has none under either name, then prints its pairing
    /// link on a line of its own behind a word the typed command does not itself spell: a
    /// terminal echoes what is typed, and the answer must not be found in the question.
    ///
    /// The link is asked for with the bridge's password in it whatever the machine's tailnet
    /// vouches for (`BRIDGE_TAILNET_AUTH=off` for this one reading, which every bridge that has
    /// `pair` understands): the app is the one reading it, over a terminal the person's own
    /// server lent, and a device the tailnet does not vouch for (a shared node) would otherwise
    /// be handed a link it cannot use. The line that carries it ends the run and is never shown.
    static let installAndPair =
        "sh -c 'b=\"$HOME/\(binary)\"; f=\"$HOME/\(formerBinary)\"; "
        + "[ -x \"$b\" ] || [ -x \"$f\" ] || \(BridgeInstall.installCommand); "
        + "[ -x \"$b\" ] || b=\"$f\"; "
        + "l=\"$(BRIDGE_TAILNET_AUTH=off \"$b\" pair --link-only --any-host 2>/dev/null)\""
        + " && printf \"\\nTAILSCODE-%s %s\\n\" PAIR \"$l\""
        + " || printf \"\\nTAILSCODE-%s\\n\" FAILED'"

    enum Ending: Sendable, Equatable {
        case link(PairingLink)
        case failed
    }

    static func ending(_ line: String) -> Ending? {
        if line == "TAILSCODE-FAILED" { return .failed }
        guard line.hasPrefix("TAILSCODE-PAIR ") else { return nil }
        return ConnectLink.firstLink(in: line).map(Ending.link) ?? .failed
    }
}
