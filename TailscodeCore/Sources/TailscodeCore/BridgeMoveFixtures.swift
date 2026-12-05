import CodingAgentKit
import Foundation

/// States of the move's board for a picture or a check, so every face of the one card each
/// client draws can be looked at with no machine to move.
public enum BridgeMoveFixtures {
    public static let names = ["offer", "offer-command", "offer-link", "running", "failed", "waiting", "moved"]

    public static func board(named name: String) -> BridgeMoveBoard? {
        var board = BridgeMoveBoard()
        switch name {
        case "offer":
            board.offers = [offer(.terminal)]
        case "offer-command":
            board.offers = [offer(.command)]
        case "offer-link":
            board.offers = [offer(.link)]
        case "running":
            board.offers = [offer(.terminal, phase: .running(lines: ["Installing tailscode-server 1.48.0"]))]
        case "failed":
            board.offers = [offer(.terminal, phase: .failed(reason: BridgeMoveReading.timedOut, lines: []))]
        case "waiting":
            var stalled = offer(
                .wait, phase: .failed(reason: BridgeMoveReading.waiting(.tooOld, agent: .openCode), lines: []))
            stalled.canWait = false
            board.offers = [stalled]
        case "moved":
            board.notices = [BridgeMoveNotice(id: profileID, machine: machine, agent: .openCode, retired: true)]
        default:
            return nil
        }
        return board
    }

    static let profileID = "fixture-studio"
    static let machine = "Studio"

    private static func offer(
        _ way: BridgeMoveOffer.Way, phase: BridgeMoveOffer.Phase = .offered
    ) -> BridgeMoveOffer {
        BridgeMoveOffer(id: profileID, machine: machine, agent: .openCode, way: way, phase: phase)
    }
}
