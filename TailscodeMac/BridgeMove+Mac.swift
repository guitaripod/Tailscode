import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarCore
import TailscodeCore

/// The move to one server on a machine (`BridgeMove`), over the servers this Mac saved.
@MainActor
enum MacBridgeMove {
    /// Called before the first listing of a launch. A run that stands on a fixture or on the
    /// one server an environment named only says what it shows of that server: nothing there is
    /// saved, so nothing there is moved.
    static func start() {
        let directory = ServerDirectory.shared
        let staged = CommandLine.arguments.contains { ["--selftest", "--bench"].contains($0) }
        guard !staged, !directory.isFromEnvironment else {
            return AgentChatsGate.declare(for: directory.savedProfiles)
        }
        NotificationCenter.default.addObserver(
            forName: ServerDirectory.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                BridgeMoveDesk.shared.look(at: ServerDirectory.shared.savedProfiles)
            }
        }
        BridgeMoveDesk.shared.start(environment(), profiles: directory.savedProfiles)
    }

    private static func environment() -> BridgeMoveEnvironment {
        BridgeMoveEnvironment(
            servers: {
                await MainActor.run {
                    let directory = ServerDirectory.shared
                    return directory.savedProfiles.map {
                        BridgeMoveEnvironment.Server(profile: $0, resting: directory.isResting($0.id))
                    }
                }
            },
            password: { id in
                await MainActor.run {
                    let directory = ServerDirectory.shared
                    return directory.savedProfiles.first { $0.id == id }.flatMap(directory.password(for:))
                }
            },
            replace: { profile, password in
                try await MainActor.run { try ServerDirectory.shared.replace(profile, password: password) }
            },
            remove: { id, survivor in
                try await MainActor.run { try ServerDirectory.shared.retire(id, survivor: survivor) }
            },
            changed: { _ in
                DispatchQueue.main.async {
                    let main = (NSApp.delegate as? AppDelegate)?.main
                    main?.refreshWelcome()
                    MachineDesk.shared.moveBoardChanged()
                    main?.sidebar.render()
                }
            },
            moved: { move in
                DispatchQueue.main.async {
                    guard let main = (NSApp.delegate as? AppDelegate)?.main else { return }
                    Task { await main.follow(move) }
                }
            },
            log: { MidgarLog.info($0, category: .connection) })
    }
}

extension MainWindowController {
    /// A server's chats are reached through the machine's one server now. The list is read
    /// again, and a pane that shows one of those chats under a name it no longer goes by (the
    /// server it was listed under is gone, or the bridge calls it by the agent's own id) is
    /// opened on the chat as it is listed now. A chat that kept both names stays as it is: the
    /// server it was dialled through still answers, and its next opening dials the bridge.
    func follow(_ move: ChatRehoming) async {
        var shown: [(pane: TranscriptViewController, sessionID: String)] = []
        splitPanes.eachPane { pane in
            guard let entry = pane.currentEntry, entry.profileID == move.from else { return }
            let now = move.session(entry.session.id)
            guard move.to != move.from || now != entry.session.id else { return }
            shown.append((pane, now))
        }
        await sidebar.refresh()
        for (pane, sessionID) in shown {
            guard
                let entry = sidebar.entries.first(where: {
                    $0.profileID == move.to && $0.session.id == sessionID
                }),
                let backend = ServerDirectory.shared.backend(forProfileID: entry.profileID)
            else { continue }
            pane.open(entry, backend: backend)
        }
    }
}
