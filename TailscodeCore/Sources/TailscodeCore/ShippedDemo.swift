import CodingAgentKit
import Foundation

/// A fleet's shipped work with nothing real in it, for a fixture, a check and a picture: two
/// machines, a week of commits, every reach a row can state and every state the section has.
public enum ShippedDemo {
    public static let query = "the model pill"

    public enum State: String, CaseIterable, Sendable {
        /// Matching's own order.
        case plain
        /// The person's model is reading the rows.
        case reading
        /// The model's pick leads, with its sentence.
        case ranked
        /// No model is filed and one that is running is offered.
        case offer
        /// A server is still reading its history.
        case partial
        /// Nobody could read the rows, and the person is asked to set up a model of their own.
        case invite
    }

    public static func commits(now: Date = Date()) -> [(profile: String, commit: WorkCommit)] {
        func made(
            _ hash: String, _ subject: String, hours: Double, _ profile: String, _ session: String,
            _ title: String, _ paths: [String], pushed: Bool? = true, release: String? = nil,
            root: String = "/home/you/Dev/atlas"
        ) -> (String, WorkCommit) {
            (
                profile,
                WorkCommit(
                    hash: hash, short: String(hash.prefix(8)), subject: subject,
                    at: now.addingTimeInterval(-hours * 3600), root: root, sessionID: session,
                    title: title, directory: root, files: paths.count + 3, paths: paths,
                    pushed: pushed, release: release)
            )
        }
        return [
            made(
                "4c1d9e72a0b3", "Wrap the model pill onto a second line on a narrow phone: the name ran under the send button", hours: 0.4,
                "desk", "demo-pill", "the model name is cut off", ["Sources/Composer/ModelPill.swift", "Sources/Composer/PillsRow.swift"], pushed: false),
            made(
                "9be07a41c2d8", "Keep the pill's width when its model changes, so the row does not jump", hours: 3,
                "desk", "demo-jump", "composer jumps when I switch models", ["Sources/Composer/ModelPill.swift"]),
            made(
                "e2a85f10b6c4", "Say which account a model runs on under the pill", hours: 26,
                "laptop", "demo-door", "which plan is this chat using", ["Sources/Composer/ModelPill.swift", "Sources/Party/PartyCard.swift"], release: "v2.3"),
            made(
                "71f3c0d9a5e6", "Fold a long paste into a card that opens it", hours: 30,
                "laptop", "demo-paste", "pasting a log floods the box", ["Sources/Composer/PasteFold.swift"], release: "v2.3"),
            made(
                "b8d2417e93fa", "Hold the list at full rate while a turn streams: the jump button fades its layer", hours: 49,
                "desk", "demo-scroll", "scrolling drops frames", ["Sources/Chat/JumpButton.swift", "Sources/Chat/ChatList.swift"], release: "v2.3"),
            made(
                "0a6e59c1d7b2", "Wrap long tool names in a step's line", hours: 75,
                "desk", "demo-steps", "tool names run off the card", ["Sources/Brain/StepLine.swift"], release: "v2.2"),
            made(
                "d41c7b9082ee", "Read the tailnet's machines once per launch", hours: 120,
                "laptop", "demo-tailnet", "tailnet window is slow to open", ["Sources/Tailnet/MachineList.swift"], pushed: nil,
                root: "/Users/you/Dev/fleet"),
        ]
    }

    public static func index(now: Date = Date(), state: State = .plain) -> ShippedSearch.Index {
        ShippedSearch.Index(
            entries: ShippedSearch.merged(
                commits(now: now).map {
                    ShippedSearch.Entry(profileID: $0.profile, profileName: $0.profile, commit: $0.commit)
                }),
            outcomes: [
                .init(profileID: "desk", name: "desk", coverage: .read(complete: state != .partial)),
                .init(profileID: "laptop", name: "laptop", coverage: .read(complete: true)),
            ])
    }

    public static let candidate = YourModelCandidate(
        address: "http://127.0.0.1:8081", model: "pennyroyal", name: "Pennyroyal", running: true,
        pinned: true, software: "llama-swap", machine: "desk")

    /// What a surface shows in a state: the board, who is reading it, and the model on offer.
    public static func scene(
        _ state: State, query: String = ShippedDemo.query, now: Date = Date()
    ) -> (board: ShippedDesk.Board, reading: String?, offer: YourModelCandidate?) {
        var board = ShippedDesk.board(query: query, index: index(now: now, state: state))
        switch state {
        case .plain, .partial, .invite:
            return (board, nil, nil)
        case .reading:
            return (board, candidate.label, nil)
        case .offer:
            return (board, nil, candidate)
        case .ranked:
            let pick = board.rows.firstIndex { $0.commit.hash.hasPrefix("9be07a41") } ?? 0
            board.rows = ShippedAsk.apply(
                ShippedAsk.Verdict(
                    order: [pick], why: "It stopped the row jumping when the model changes."),
                to: board.rows)
            board.ranking = .ranked(writer: candidate.label, place: "on desk")
            return (board, nil, nil)
        }
    }

    /// What a search box shows in a state, as its live section is handed it.
    public static func face(
        _ state: State, query: String = ShippedDemo.query, now: Date = Date(), serial: Int = 0
    ) -> ShippedLive.Face {
        let scene = scene(state, query: query, now: now)
        return ShippedLive.Face(
            serial: serial, query: query, board: scene.board, reading: scene.reading, offer: scene.offer,
            invites: state == .invite)
    }
}
