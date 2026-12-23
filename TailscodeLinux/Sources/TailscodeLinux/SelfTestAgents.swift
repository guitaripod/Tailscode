import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A source that answers from the board it was given and counts what it was asked, so a button's trip
/// can be held in the air, answered one way or another, and counted.
final class ScriptedAgentsSource: AgentsSource, @unchecked Sendable {
    private let lock = NSLock()
    let now: Date
    private var _board: AgentBoard
    private var readers: [AsyncStream<AgentBoard>.Continuation] = []
    private var held = false
    private var _opens = 0
    private var _closes = 0
    private var _approves: [(String, Bool)] = []
    private var _answers: [String] = []
    private var _stops: [String] = []
    private var _nudges: [String] = []
    private var _watches: [String] = []
    private var _stopReply: AgentTower.Reply = .sent
    private var _nudgeReply: AgentTower.Reply = .sent
    private var _approveReply: AgentTower.Reply = .sent

    init(now: Date, board: AgentBoard? = nil) {
        self.now = now
        _board = board ?? AgentDemo.board(now: now)
    }

    var board: AgentBoard { locked { _board } }

    /// Says another board to whoever is listening.
    func publish(_ board: AgentBoard) {
        locked { () -> [AsyncStream<AgentBoard>.Continuation] in
            _board = board
            return readers
        }.forEach { $0.yield(board) }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    var opens: Int { locked { _opens } }
    var closes: Int { locked { _closes } }
    var approves: [(String, Bool)] { locked { _approves } }
    var answers: [String] { locked { _answers } }
    var stops: [String] { locked { _stops } }
    var nudges: [String] { locked { _nudges } }
    var watches: [String] { locked { _watches } }
    func hold(_ on: Bool) { locked { held = on } }
    func reply(approve: AgentTower.Reply? = nil, stop: AgentTower.Reply? = nil, nudge: AgentTower.Reply? = nil) {
        locked {
            if let approve { _approveReply = approve }
            if let stop { _stopReply = stop }
            if let nudge { _nudgeReply = nudge }
        }
    }

    private func waitWhileHeld() async {
        while locked({ held }) { try? await Task.sleep(for: .milliseconds(10)) }
    }

    func open() async { locked { _opens += 1 } }
    func close() async { locked { _closes += 1 } }

    func boards() async -> AsyncStream<AgentBoard> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: AgentBoard.self, bufferingPolicy: .bufferingNewest(1))
        locked { readers.append(continuation) }
        continuation.yield(board)
        return stream
    }

    func facts(for key: String) async -> AsyncStream<AgentFacts?> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: AgentFacts?.self, bufferingPolicy: .bufferingNewest(1))
        continuation.yield(DemoAgentsSource.facts(for: key, now: now))
        return stream
    }

    func hour() async -> AgentHour { AgentDemo.hour(now: Date()) }

    func approve(_ key: String, ask: String, allow: Bool) async -> AgentTower.Reply {
        locked { _approves.append((key, allow)) }
        await waitWhileHeld()
        return locked { _approveReply }
    }

    func answer(_ key: String, ask: String, option: String) async -> AgentTower.Reply {
        locked { _answers.append(option) }
        await waitWhileHeld()
        return .sent
    }

    func stop(_ key: String) async -> AgentTower.Reply {
        locked { _stops.append(key) }
        await waitWhileHeld()
        return locked { _stopReply }
    }

    func nudge(_ key: String, text: String) async -> AgentTower.Reply {
        locked { _nudges.append(text) }
        await waitWhileHeld()
        return locked { _nudgeReply }
    }

    func watch(_ key: String) async { locked { _watches.append(key) } }
}

final class AgentsHookLog: @unchecked Sendable {
    private let lock = NSLock()
    private var _opened: [(String, String?)] = []
    private var _asked: [String] = []
    private var _proceed: (@Sendable () -> Void)?
    private var _styleOpened = 0

    var styleOpened: Int { lock.withLock { _styleOpened } }

    var opened: [(String, String?)] { lock.withLock { _opened } }
    var asked: [String] { lock.withLock { _asked } }

    func opened(_ key: String, _ draft: String?) { lock.withLock { _opened.append((key, draft)) } }

    func asked(_ title: String, _ proceed: @escaping @Sendable () -> Void) {
        lock.withLock {
            _asked.append(title)
            _proceed = proceed
        }
    }

    func confirm() {
        let work = lock.withLock { () -> (@Sendable () -> Void)? in
            defer { _proceed = nil }
            return _proceed
        }
        work?()
    }

    var hooks: AgentsHooks {
        AgentsHooks(
            openChat: { [self] key, draft in opened(key, draft) },
            confirmStop: { [self] title, proceed in asked(title, proceed) },
            openStyle: { [self] in lock.withLock { _styleOpened += 1 } })
    }
}

extension SelfTest {
    /// What leads to the Colosseum and says what is in it while it is shut: the sidebar's card, the
    /// orb, and the shortcut.
    static func checkAgents() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        MatrixTheme.install()
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("agents: \(label)") }
            claims += 1
        }
        try expect(
            ShortcutRegistry.all.first { $0.id == "view.agents" }?.defaults.contains("ctrl+shift+a") == true,
            "the shortcut is bound to Ctrl+Shift+A")
        try expect(
            MainWindow.orbDestination(secondary: false, control: false) == .chat
                && MainWindow.orbDestination(secondary: true, control: false) == .board
                && MainWindow.orbDestination(secondary: false, control: true) == .board,
            "the orb's plain press still opens its chat; a right click or control opens the Colosseum")
        try expect(OrbPainter.tooltip("2 working").contains("Colosseum"), "and its tooltip says so")
        let sheet = KeySheet(keys: ShortcutSet.build(overrides: [:]), vim: false, platform: .linux)
        try expect(
            sheet.sections.flatMap(\.rows).contains {
                $0.title.contains("Colosseum") && $0.legends.contains { $0.strokes == [["Ctrl", "Shift", "A"]] }
            }, "and the key sheet lists it")
        return claims + (try checkAgentsEntry(expect: expect, pump: ColosseumCheck.pump))
    }
}
