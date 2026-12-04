import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// The move as a client holds it: one engine for the launch, the board it last published, and
/// the presses of the one card every client draws. A client gives it the ways to read and change
/// its saved servers once, then only says when to look again.
public final class BridgeMoveDesk: @unchecked Sendable {
    public static let shared = BridgeMoveDesk()

    private let lock = NSLock()
    private var held = BridgeMoveBoard.empty
    private var looked = false
    private var engine: BridgeMove?

    public init() {}

    public var board: BridgeMoveBoard { lock.withLock { held } }

    /// Whether the board is what a look found, and not only what a launch starts with. A window
    /// that has nothing but the move to show waits for this before it says there is nothing.
    public var hasLooked: Bool { lock.withLock { looked } }

    /// Called once, before the first listing of a launch: what each saved bridge is asked for
    /// is settled from what the last launch learned, and the first look starts.
    public func start(
        _ environment: BridgeMoveEnvironment, profiles: [ConnectionProfile],
        memory: BridgeMoveMemoryStore = .device
    ) {
        AgentChatsGate.declare(for: profiles)
        var environment = environment
        let changed = environment.changed
        environment.changed = { [weak self] board in
            self?.hold(board)
            changed(board)
        }
        let engine = BridgeMove(environment: environment, memory: memory)
        lock.withLock { self.engine = engine }
        look()
    }

    /// Stands the desk on a board with no engine behind it, for a picture or a check of the
    /// card: nothing is looked at, and a press changes nothing.
    public func stand(on board: BridgeMoveBoard) {
        lock.withLock {
            engine = nil
            held = board
            looked = true
        }
    }

    /// The saved servers changed, or the app came back to the front.
    public func look(at profiles: [ConnectionProfile]? = nil) {
        if let profiles { AgentChatsGate.declare(for: profiles) }
        guard let engine = lock.withLock({ self.engine }) else { return }
        Task { await engine.run() }
    }

    /// A pairing link was opened. The id of the saved server that became the link's bridge, or
    /// nil for a link that is a server of its own.
    public func accept(_ link: PairingLink) async -> String? {
        guard let engine = lock.withLock({ self.engine }) else { return nil }
        return await engine.accept(link)
    }

    /// The card's first answer. False for news the desk does not act on itself: found agents
    /// are added by the client that holds the machine's backend.
    @discardableResult
    public func primary(_ news: MachineNews) -> Bool {
        switch news.subject {
        case .offer(let offer): send { await $0.take(offer.id) }
        case .moved(let notice): send { await $0.acknowledge(notice.id) }
        case .agents: return false
        }
        return true
    }

    @discardableResult
    public func secondary(_ news: MachineNews) -> Bool {
        switch news.subject {
        case .offer(let offer): send { await $0.decline(offer.id) }
        case .moved(let notice): send { await $0.acknowledge(notice.id) }
        case .agents: return false
        }
        return true
    }

    /// The empty window's welcome was answered with the move's own press (`EmptyWelcome.Intent.move`).
    public func take(_ offer: BridgeMoveOffer) {
        send { await $0.take(offer.id) }
    }

    /// The moving day's one press (`MovingDay.Answer.moveEverything`).
    public func takeEverything() {
        send { await $0.takeEverything() }
    }

    /// The moving day was closed: its rows said every notice there was.
    public func acknowledgeAll() {
        send { await $0.acknowledgeAll() }
    }

    /// The server's own settings bring a put-off offer back to where it is drawn.
    public func reoffer(_ profileID: String) {
        send { await $0.reoffer(profileID) }
    }

    private func hold(_ board: BridgeMoveBoard) {
        lock.withLock {
            held = board
            looked = true
        }
    }

    private func send(_ work: @escaping @Sendable (BridgeMove) async -> Void) {
        guard let engine = lock.withLock({ self.engine }) else { return }
        Task { await work(engine) }
    }
}
