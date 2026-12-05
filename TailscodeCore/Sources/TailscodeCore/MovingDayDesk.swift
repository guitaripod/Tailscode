import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// The moving day as a client holds it: whether the screen is owed at this launch, what it
/// shows now, and what its two answers do. The screen is owed once, on the first launch that
/// finds a former server saved, and stays owed until it is closed, so an app quit in the middle
/// of it opens on it again.
public final class MovingDayDesk: @unchecked Sendable {
    public static let shared = MovingDayDesk()

    public static let seenKey = "tailscode.movingDay.seen"

    private let lock = NSLock()
    private var fixture: MovingDay?
    private let move: BridgeMoveDesk
    private let defaults: UserDefaults

    public init(move: BridgeMoveDesk = .shared, defaults: UserDefaults = .standard) {
        self.move = move
        self.defaults = defaults
    }

    /// Stands the desk on a day with nothing behind it, for a picture or a check of the screen:
    /// it is owed whatever is saved, and a press changes nothing.
    public func stand(on day: MovingDay) {
        lock.withLock { fixture = day }
    }

    public var isStaged: Bool { lock.withLock { fixture != nil } }

    public func isDue(servers: [BridgeMoveEnvironment.Server]) -> Bool {
        if isStaged { return true }
        guard !defaults.bool(forKey: Self.seenKey) else { return false }
        return servers.contains { AgentChatsGate.isAgentsOwn($0.profile) && !$0.resting }
    }

    public func day(servers: [BridgeMoveEnvironment.Server]) -> MovingDay {
        lock.withLock { fixture } ?? MovingDay.make(servers: servers, board: move.board)
    }

    /// One of the screen's two answers. True when the answer closes the screen.
    @discardableResult
    public func press(_ answer: MovingDay.Answer) -> Bool {
        switch answer {
        case .moveEverything:
            move.takeEverything()
            return false
        case .finish, .later:
            close()
            return true
        }
    }

    /// A press on a row that hands its offer to the move. Copying a command and pasting a link
    /// are the client's own.
    public func take(_ row: MovingDay.Row) {
        guard let offer = row.offer else { return }
        move.take(offer)
    }

    private func close() {
        guard !isStaged else { return }
        defaults.set(true, forKey: Self.seenKey)
        move.acknowledgeAll()
    }
}

/// States of the moving day for a picture or a check, so every face of the screen can be looked
/// at with no machine to move.
public enum MovingDayFixtures {
    public static let names = ["looking", "ready", "running", "mixed", "busy", "done"]

    public static func day(named name: String) -> MovingDay? {
        let opencode = server("fixture-studio-opencode", "Studio", .openCode, 4096)
        let pi = server("fixture-studio-pi", "Studio", .omp, 4099)
        let attic = server("fixture-attic", "Attic", .openCode, 4096)
        let cabin = server("fixture-cabin", "Cabin", .omp, 4099)
        let movedPi = BridgeMoveNotice(
            id: "fixture-studio", machine: "Studio", agent: .omp, from: pi.profile.id, retired: true)
        var board = BridgeMoveBoard()
        var servers = [opencode, attic]
        switch name {
        case "looking":
            servers = [opencode, pi, attic]
        case "ready":
            board.notices = [movedPi]
            board.offers = [offer(opencode, .update), offer(attic, .terminal)]
        case "running":
            board.notices = [movedPi]
            board.offers = [
                offer(opencode, .update, phase: .running(lines: ["Downloading tailscode-server 1.50.0"])),
                offer(attic, .terminal),
            ]
        case "mixed":
            servers = [opencode, attic, cabin]
            board.notices = [movedPi]
            board.offers = [
                offer(opencode, .terminal, phase: .failed(reason: BridgeMoveReading.timedOut, lines: [])),
                offer(attic, .command),
            ]
            board.stalled = [
                BridgeMoveOffer(
                    id: cabin.profile.id, machine: "Cabin", agent: .omp, way: .wait,
                    phase: .failed(reason: BridgeMoveReading.waiting(.away, agent: .omp), lines: []), wait: .away)
            ]
        case "busy":
            servers = [opencode]
            board.notices = [movedPi]
            board.stalled = [
                BridgeMoveOffer(
                    id: opencode.profile.id, machine: "Studio", agent: .openCode, way: .wait,
                    phase: .failed(reason: BridgeMoveReading.waiting(.busy, agent: .openCode), lines: []),
                    wait: .busy)
            ]
        case "done":
            servers = []
            board.notices = [
                BridgeMoveNotice(
                    id: "fixture-studio", machine: "Studio", agent: .openCode, from: opencode.profile.id,
                    retired: true),
                movedPi,
                BridgeMoveNotice(
                    id: attic.profile.id, machine: "Attic", agent: .openCode, from: attic.profile.id, retired: true),
            ]
        default:
            return nil
        }
        return MovingDay.make(servers: servers, board: board)
    }

    private static func server(
        _ id: String, _ name: String, _ agent: AgentType, _ port: Int
    ) -> BridgeMoveEnvironment.Server {
        BridgeMoveEnvironment.Server(
            profile: ConnectionProfile(
                id: id, name: name, backend: agent,
                baseURL: URL(string: "http://\(name.lowercased()).example.ts.net:\(port)")!, username: "opencode"))
    }

    private static func offer(
        _ server: BridgeMoveEnvironment.Server, _ way: BridgeMoveOffer.Way,
        phase: BridgeMoveOffer.Phase = .offered
    ) -> BridgeMoveOffer {
        BridgeMoveOffer(
            id: server.profile.id, machine: server.profile.name, agent: server.profile.backend, way: way,
            phase: phase)
    }
}
