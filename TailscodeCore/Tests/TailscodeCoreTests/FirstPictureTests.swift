import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private final class NoSecrets: SecretStore, @unchecked Sendable {
    func value(for key: String) throws -> String? { nil }
    func setValue(_ value: String, for key: String) throws {}
    func removeValue(for key: String) throws {}
}

/// A tailscode-server that can set its machine up, played over the real wire: what it answers is what
/// `PictureSetup` of 1.91 answers.
private final class FakeServer: SetupHTTPFetching, @unchecked Sendable {
    struct Machine {
        var card: String? = "NVIDIA GeForce RTX 4090"
        var memoryMB = 24_564
        var status = 200
        var reason: String?
        var installed = false
        var failure: String?
        var job: SetupJob?
        var perLook = 0.4
    }

    private let lock = NSLock()
    private var machines: [String: Machine]
    private var asked: [SetupHTTPRequest] = []

    init(_ machines: [String: Machine]) { self.machines = machines }

    var requests: [SetupHTTPRequest] { lock.withLock { asked } }

    func change(_ host: String, _ edit: (inout Machine) -> Void) { lock.withLock { edit(&machines[host]!) } }

    func send(_ request: SetupHTTPRequest) async throws -> VoiceHTTPAnswer {
        try lock.withLock {
            asked.append(request)
            guard var machine = machines[request.url.host ?? ""] else { throw URLError(.cannotConnectToHost) }
            defer { machines[request.url.host ?? ""] = machine }
            guard machine.status == 200 else { return VoiceHTTPAnswer(status: machine.status, body: Data()) }
            switch (request.method, request.url.path) {
            case (.get, "/setup"): return answer([report(of: machine)])
            case (.post, "/setup/fix"):
                machine.failure = nil
                machine.job = SetupJob(
                    id: "pictures-1", fix: "media.install", state: .running, step: "download", fraction: 0, bytesDone: 0,
                    bytesTotal: 25_000_000_000)
                return answer(machine.job!)
            case (.delete, _):
                machine.job = nil
                return answer(["cancelled": true])
            default:
                guard var job = machine.job else { return VoiceHTTPAnswer(status: 404, body: Data()) }
                let done = min(1, (job.fraction ?? 0) + machine.perLook)
                job.fraction = done
                job.bytesDone = Int64(done * 25_000_000_000)
                if done >= 1 {
                    job.state = .succeeded
                    machine.installed = true
                }
                if let failure = machine.failure {
                    job.state = .failed
                    job.failure = failure
                }
                machine.job = job
                return answer(job)
            }
        }
    }

    private func answer<T: Encodable>(_ value: T) -> VoiceHTTPAnswer {
        VoiceHTTPAnswer(status: 200, body: (try? SetupCodec.encode(value)) ?? Data())
    }

    private func report(of machine: Machine) -> SetupReport {
        var facts = ["port": "8188", "freeMB": "900000", "memoryMB": "\(machine.memoryMB)"]
        facts["card"] = machine.card
        facts["reason"] = machine.reason
        facts["lastFailure"] = machine.failure
        let id = "media.install"
        if machine.installed {
            return SetupReport(capability: "media", ready: true, checks: [SetupCheck(id: id, state: .ok, facts: ["port": "8188"])])
        }
        if let job = machine.job, !job.state.isSettled {
            facts["job"] = job.id
            return SetupReport(capability: "media", ready: false, checks: [SetupCheck(id: id, state: .working, facts: facts)], job: job)
        }
        if machine.reason == "noDisk" {
            facts["needMB"] = "26000"
            facts["freeMB"] = "9000"
            return SetupReport(capability: "media", ready: false, checks: [SetupCheck(id: id, state: .blocked, facts: facts)])
        }
        if machine.reason != nil {
            return SetupReport(capability: "media", available: false, ready: false, checks: [SetupCheck(id: id, state: .unavailable, facts: facts)])
        }
        return SetupReport(
            capability: "media", ready: false,
            checks: [SetupCheck(id: id, state: .todo, facts: facts, fix: SetupFix(id: id, bytes: 24_843_091_112))])
    }
}

private final class Faces: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [FirstPicture] = []

    func add(_ face: FirstPicture) { lock.withLock { seen.append(face) } }
    var all: [FirstPicture] { lock.withLock { seen } }

    func first(within seconds: Double = 20, where matches: (FirstPicture) -> Bool) async -> FirstPicture? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let face = all.first(where: matches) { return face }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }
}

@Suite("First picture")
struct FirstPictureTests {
    private let english = Locale(identifier: "en_US")

    private func home(_ name: String) -> PictureServer {
        PictureServer(id: name, name: name, url: URL(string: "http://\(name):4098")!, authorization: "Basic abc")
    }

    private func desk(_ server: FakeServer, _ names: [String]) -> FirstPictureDesk {
        let homes = PictureServers { [homes = names.map(home)] in homes }
        let quiet = MediaReadiness(doctor: { _ in
            MediaDoctor(transport: MediaTransport(get: { _, _ in throw MediaTransportError.refused }, reach: { _ in .refused }))
        })
        let setups = SetupDesk(
            secrets: NoSecrets(), http: server, sources: [MediaSetupSource(readiness: quiet, homes: homes, http: server, used: { _ in false })])
        return FirstPictureDesk(setups: setups, homes: homes, http: server, interval: 0.2)
    }

    private func face(_ machine: FakeServer.Machine, named name: String = "arch") async -> FirstPicture {
        let answer = await PictureServerWire(http: FakeServer([name: machine])).report(of: home(name))
        let candidate = PictureCandidate(home: home(name), answer: answer)
        return FirstPicture.reading(candidate, among: [candidate], snapshot: nil, locale: english)
    }

    @Test("One computer that can: its card, what it takes and one button")
    func offer() async {
        let face = await face(.init())
        #expect(face.phase == .offer)
        #expect(face.button == FirstPicture.Button(title: "Set Up", act: .setUp))
        #expect(face.facts.map(\.words) == ["arch · RTX 4090", "23 GB to download, once", "Free, and nothing leaves your network"])
        #expect(face.note?.contains("personal and research use only") == true)
        #expect(face.develops == 1 && !face.stirs)
        #expect(face.choices.isEmpty)
    }

    @Test("Every obstacle is said in words, and none offers a button that cannot work")
    func obstacles() async {
        for reason in ["system", "card", "smallCard", "services", "tailnet", "taken", "something new"] {
            var machine = FakeServer.Machine()
            machine.reason = reason
            let face = await face(machine)
            #expect(face.phase == .impossible, "\(reason)")
            #expect(face.button?.act == .lookAgain, "\(reason)")
            #expect(!face.body.isEmpty && (reason != "something new" || !face.body.contains(reason)), "\(reason)")
        }
        var full = FakeServer.Machine()
        full.reason = "noDisk"
        #expect(await face(full).body == "It takes 25 GB of disk and 8.8 GB is free.")
        var old = FakeServer.Machine()
        old.status = 404
        #expect(await face(old).button == FirstPicture.Button(title: "Update arch", act: .openServer("arch")))
        old.status = 401
        #expect(await face(old).phase == .trouble)
        #expect(FirstPicture.reading(nil, among: [], snapshot: nil).phase == .impossible)
    }

    @Test("The computer already at it is the one, then the one with the biggest card")
    func best() async {
        var small = FakeServer.Machine()
        small.memoryMB = 12_000
        var none = FakeServer.Machine()
        none.reason = "card"
        let server = FakeServer(["laptop": none, "small": small, "big": .init(), "away": .init()])
        server.change("away") { $0.status = 500 }
        let wire = PictureServerWire(http: server)
        var candidates: [PictureCandidate] = []
        for name in ["laptop", "away", "small", "big"] {
            candidates.append(PictureCandidate(home: home(name), answer: await wire.report(of: home(name))))
        }
        #expect(PictureCandidate.best(of: candidates)?.home.id == "big")
        let face = FirstPicture.reading(PictureCandidate.best(of: candidates), among: candidates, snapshot: nil)
        #expect(face.choices.map(\.name) == ["small", "big"])
        #expect(face.choices.map(\.chosen) == [false, true])
        server.change("small") { $0.job = SetupJob(id: "pictures-1", fix: "media.install", state: .running) }
        candidates[2] = PictureCandidate(home: home("small"), answer: await wire.report(of: home("small")))
        #expect(PictureCandidate.best(of: candidates)?.home.id == "small")
    }

    @Test("One press goes all the way to a renderer, and the sign-in goes with every request")
    func onePress() async throws {
        let server = FakeServer(["arch": .init()])
        let desk = desk(server, ["arch"])
        let faces = Faces()
        let lifetime = PaneLifetime()
        desk.follow(lifetime: lifetime) { faces.add($0) }
        #expect(await faces.first { $0.phase == .offer } != nil)
        await desk.act(.setUp)
        let working = try #require(await faces.first { $0.phase == .working && ($0.fraction ?? 0) > 0 })
        #expect(working.canStop && working.stirs)
        #expect(working.develops > 0.08 && working.develops < 1)
        let ready = try #require(await faces.first { $0.phase == .ready })
        #expect(ready.endpoint == ForgeEndpoint(host: "arch", port: 8188))
        #expect(server.requests.allSatisfy { $0.authorization == "Basic abc" })
        #expect(server.requests.filter { $0.method == .post }.count == 1)
        lifetime.cancelAll()
    }

    @Test("One that stopped says why, keeps how far it came and goes on from the same button")
    func stopped() async throws {
        let server = FakeServer(["arch": .init(perLook: 0.1)])
        let desk = desk(server, ["arch"])
        let faces = Faces()
        let lifetime = PaneLifetime()
        desk.follow(lifetime: lifetime) { faces.add($0) }
        _ = await faces.first { $0.phase == .offer }
        await desk.act(.setUp)
        _ = await faces.first { ($0.fraction ?? 0) > 0 }
        server.change("arch") { $0.failure = "driver" }
        let stopped = try #require(await faces.first { $0.phase == .trouble })
        #expect(stopped.body.contains("driver"))
        #expect(stopped.button == FirstPicture.Button(title: "Go On", act: .setUp))
        lifetime.cancelAll()
    }

    @Test("Coming back finds the install where it has got to, and stopping it gives the offer back")
    func resumed() async throws {
        let server = FakeServer(["arch": .init(perLook: 0.01)])
        server.change("arch") { $0.job = SetupJob(id: "pictures-1", fix: "media.install", state: .running, step: "download", fraction: 0.5) }
        let desk = desk(server, ["arch"])
        let faces = Faces()
        let lifetime = PaneLifetime()
        desk.follow(lifetime: lifetime) { faces.add($0) }
        #expect(await faces.first { $0.phase == .working && ($0.fraction ?? 0) >= 0.5 } != nil)
        await desk.stop()
        #expect(await faces.first { $0.phase == .offer } != nil)
        lifetime.cancelAll()
    }

    @Test("The shared checklist has the same one press, and a machine without a card is not offered at all")
    func checklist() async throws {
        let endpoint = ForgeEndpoint(host: "arch")
        let server = FakeServer(["arch": .init()])
        let homes = PictureServers { [home = home("arch")] in [home] }
        let quiet = MediaReadiness(doctor: { _ in
            MediaDoctor(transport: MediaTransport(get: { _, _ in throw MediaTransportError.refused }, reach: { _ in .refused }))
        })
        let source = MediaSetupSource(readiness: quiet, homes: homes, http: server, used: { _ in true })
        guard case .report(let report) = await source.report(for: .media(endpoint)) else {
            Issue.record("a report")
            return
        }
        let list = SetupChecklist(snapshot: SetupSnapshot(target: .media(endpoint), phase: .loaded, report: report), focus: .pictures)
        #expect(list.rows.map(\.id) == ["media.install"])
        #expect(list.primary == .setUp(label: "Set up"))
        #expect(list.headline == "This computer can make pictures")
        server.change("arch") { $0.reason = "card" }
        guard case .report(let none) = await source.report(for: .media(endpoint)) else {
            Issue.record("a report")
            return
        }
        #expect(SetupCapabilityRow.row(for: SetupSnapshot(target: .media(endpoint), phase: .loaded, report: none)) == nil)
    }

    @Test("The picture comes out of noise: the same every time, and closer to the end the further it is")
    func birth() {
        let birth = PictureBirth(width: 48, height: 56)
        let whole = birth.frame(progress: 1, seed: 1)
        #expect(whole == PictureBirth.finished(width: 48, height: 56))
        #expect(birth.frame(progress: 0.4, seed: 7) == birth.frame(progress: 0.4, seed: 7))
        #expect(birth.frame(progress: 0.4, seed: 7) != birth.frame(progress: 0.4, seed: 8))
        func distance(_ progress: Double) -> Int {
            zip(birth.frame(progress: progress, seed: 3).bytes, whole.bytes).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        }
        let steps = [0, 0.2, 0.4, 0.6, 0.8, 0.95].map(distance)
        #expect(steps == steps.sorted(by: >))
        #expect(birth.frame(progress: .nan, seed: 1).bytes.count == 48 * 56 * 4)
    }

    @Test func anIdeaIsAskedForOnlyAsItWasPicked() {
        for idea in FirstPictureIdea.all {
            #expect(FirstPictureIdea.asked(in: idea.prompt) == idea)
            #expect(FirstPictureIdea.asked(in: idea.prompt + " At night.") == nil)
        }
        #expect(FirstPictureIdea.asked(in: "") == nil)
        #expect(FirstPicture.staged("ready")?.asked.body != FirstPicture.staged("ready")?.body)
        #expect(FirstPicture.staged("working")?.asked == FirstPicture.staged("working"))
    }
}
