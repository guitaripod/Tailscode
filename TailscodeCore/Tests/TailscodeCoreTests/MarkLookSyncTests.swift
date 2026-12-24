import CodingAgentKit
import Foundation
import Synchronization
import Testing

@testable import TailscodeCore

/// An icon chosen on one device is worn on every device with the same servers, whoever was away and
/// whichever server was asleep.
@Suite struct MarkLookSyncTests {
    /// A server as the real one behaves: it folds in what it is sent and reads none of it.
    private final class Server: Sendable {
        struct State {
            var shelf: [String: SharedChoice] = [:]
            var isAsleep = false
            var isOld = false
            var asked = 0
        }
        let state = Mutex(State())

        var shelf: [String: SharedChoice] { state.withLock { $0.shelf } }

        func merge(_ choices: [String: SharedChoice]) throws -> [String: SharedChoice]? {
            try state.withLock {
                $0.asked += 1
                if $0.isAsleep { throw CancellationError() }
                if $0.isOld { return nil }
                $0.shelf.merge(choices)
                return $0.shelf
            }
        }

        func answering(as id: String) -> MarkLookSync.Server { MarkLookSync.Server(id: id) { try self.merge($0) } }
    }

    /// One device: its own copy and its own sync.
    private final class Device: Sendable {
        let ledger = Mutex(MarkLookLedger())
        let servers: Mutex<[MarkLookSync.Server]>
        let sync = Mutex<MarkLookSync?>(nil)

        init(_ servers: [MarkLookSync.Server]) {
            self.servers = Mutex(servers)
            let desk = MarkLookSync.Desk(
                choices: { [unowned self] in self.ledger.withLock { $0.choices } },
                merge: { [unowned self] told in self.ledger.withLock { $0.choices.merge(told) } })
            sync.withLock { $0 = MarkLookSync(desk: desk, pause: .milliseconds(5)) }
        }

        var looks: MarkLooks { ledger.withLock { $0.looks } }
        var desk: MarkLookSync { sync.withLock { $0! } }

        func start() { desk.configure { [unowned self] in self.servers.withLock { $0 } } }

        func choose(at seconds: Double, _ change: (inout MarkLooks) -> Void) {
            ledger.withLock {
                let before = $0.looks
                var after = before
                change(&after)
                $0.record(from: before, to: after, now: Date(timeIntervalSince1970: seconds))
            }
        }
    }

    private func soon(_ what: Comment, _ holds: @Sendable () -> Bool) async {
        for _ in 0..<1200 where !holds() { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(holds(), what)
    }

    private let opus = MarkSubject.model(id: "claude-opus-5-6", name: "Opus 5.6", maker: .claude)

    @Test func aLedgerReadsBackWhatWasChosen() {
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .hermes, badge: .mark(.byteDance)), for: .house(.claude))
        looks.set(MarkChoice(badge: .none), for: opus)
        looks.corner = .service
        var ledger = MarkLookLedger()
        ledger.record(from: .automatic, to: looks)
        #expect(ledger.looks == looks)
        #expect(ledger.choices.count == 3)
        ledger.record(from: looks, to: .automatic)
        #expect(ledger.looks.isAutomatic)
        #expect(ledger.choices.values.allSatisfy { $0.value == nil } && ledger.choices.count == 3)
    }

    @Test func iconsChosenBeforeDevicesSharedThemAreKeptAndNeverUndoALaterOne() throws {
        var old = MarkLooks()
        old.set(MarkChoice(mark: .kiro), for: .house(.claude))
        old.set(MarkChoice(mark: .goose), for: .house(.openAI))
        let stored = try JSONEncoder().encode(old)
        var here = MarkLookLedger(shared: nil, looks: stored)
        #expect(here.looks == old)
        var there = MarkLookLedger()
        there.record(from: .automatic, to: { var looks = MarkLooks(); looks.set(MarkChoice(mark: .hermes), for: .house(.claude)); return looks }())
        here.choices.merge(there.choices)
        #expect(here.looks.house(.claude).mark == .hermes && here.looks.house(.openAI).mark == .goose)
        let kept = MarkLookLedger(shared: try JSONEncoder().encode(here.choices), looks: stored)
        #expect(kept == here)
    }

    @Test func aChoiceFromALaterVersionGoesThroughAnOlderOneUnharmed() {
        let later = SharedChoice(value: #"{"mark":"a character of 2028"}"#, at: 50)
        var ledger = MarkLookLedger(choices: ["house:claude": later, "shape:round": later, "corner": SharedChoice(value: "hat", at: 3)])
        #expect(ledger.looks.isAutomatic)
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .goose), for: .house(.openAI))
        ledger.record(from: .automatic, to: looks)
        #expect(ledger.choices["house:claude"] == later && ledger.choices["shape:round"] == later)
        ledger.record(from: looks, to: .automatic)
        #expect(ledger.choices["house:claude"]?.value == nil)
    }

    @Test func aChoiceReachesTheOtherDeviceAndSoDoesTakingItBack() async {
        let server = Server()
        let phone = Device([server.answering(as: "arch")]), desk = Device([server.answering(as: "arch")])
        phone.choose(at: 10) { $0.set(MarkChoice(mark: .hermes), for: opus) }
        desk.choose(at: 20) { $0.set(MarkChoice(mark: .goose), for: .house(.openAI)) }
        phone.start()
        await soon("the server hears of the phone's") { !server.shelf.isEmpty }
        desk.start()
        await soon("both choices reach the desk") { desk.looks.count == 2 }
        phone.desk.schedule()
        await soon("and the phone") { phone.looks == desk.looks }
        desk.choose(at: 5) { $0.set(MarkChoice(), for: opus) }
        desk.desk.schedule()
        await soon("the server hears it was taken back") { MarkLookLedger(choices: server.shelf).looks.count == 1 }
        phone.desk.schedule()
        await soon("a desk whose clock is behind still takes it back") { phone.looks.count == 1 && phone.looks == desk.looks }
    }

    @Test func aDeviceWithTwoServersCarriesTheNewsBetweenThemAndASleepingOneHoldsNobodyUp() async {
        let arch = Server(), mac = Server(), away = Server()
        away.state.withLock { $0.isAsleep = true }
        mac.state.withLock {
            var ledger = MarkLookLedger()
            var looks = MarkLooks()
            looks.set(MarkChoice(mark: .kiro), for: .house(.claude))
            ledger.record(from: .automatic, to: looks, now: Date(timeIntervalSince1970: 9))
            $0.shelf = ledger.choices
        }
        let phone = Device([arch.answering(as: "arch"), away.answering(as: "away"), mac.answering(as: "mac")])
        phone.choose(at: 10) { $0.corner = .nothing }
        phone.start()
        await soon("both servers that are awake end alike") { arch.shelf == mac.shelf && arch.shelf.count == 2 }
        await soon("and the phone with them") { phone.looks.house(.claude).mark == .kiro && phone.looks.corner == .nothing }
    }

    @Test func anOldServerIsSaidToBeOldAndASettledOneIsLeftAlone() async {
        let old = Server(), new = Server()
        old.state.withLock { $0.isOld = true }
        let phone = Device([old.answering(as: "old")])
        phone.start()
        await soon("a server that keeps no icons is told of") { phone.desk.needsNewerServer }
        phone.servers.withLock { $0.append(new.answering(as: "new")) }
        phone.desk.schedule()
        await soon("one that does is enough") { !phone.desk.needsNewerServer }
        try? await Task.sleep(for: .milliseconds(60))
        #expect(new.state.withLock { $0.asked } == 1)
        #expect(old.state.withLock { $0.asked } == 2)
    }

    /// Against a real server on a scratch folder, over HTTP and its stream:
    /// `TAILSCODE_LIVE_BRIDGE=http://127.0.0.1:14199 TAILSCODE_LIVE_PASSWORD=scratch swift test --filter MarkLookSyncTests`.
    @Test func overARealServerAnOpenAppHearsOfAChoiceByItself() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let url = env["TAILSCODE_LIVE_BRIDGE"].flatMap(URL.init(string:)), let password = env["TAILSCODE_LIVE_PASSWORD"]
        else { return }
        func backend() -> BridgeBackend {
            BridgeBackend(config: ServerConfig(baseURL: url, credentials: BasicCredentials(username: "claude", password: password)))
        }
        let phone = Device([try #require(MarkLookSync.Server(id: "live", backend: backend()))])
        let desk = Device([try #require(MarkLookSync.Server(id: "live", backend: backend()))])
        let topics = try #require(await backend().machineEvents())
        let follow = Task { for await topic in topics where topic == "choices" { desk.desk.schedule() } }
        defer { follow.cancel() }
        desk.start()
        try await Task.sleep(for: .seconds(1))
        #expect(desk.looks.isAutomatic, "the scratch server starts empty")
        let began = ContinuousClock.now
        phone.choose(at: Date().timeIntervalSince1970) { $0.set(MarkChoice(mark: .hermes, badge: .mark(.goose)), for: opus) }
        phone.start()
        await soon("the open desk wears it") { desk.looks == phone.looks && desk.looks.count == 1 }
        print("a choice was worn on the other device after \(ContinuousClock.now - began)")
        phone.choose(at: Date().timeIntervalSince1970) { $0 = .automatic }
        phone.desk.schedule()
        await soon("and drops it again") { desk.looks.isAutomatic }
        #expect(!desk.desk.needsNewerServer)
    }
}
