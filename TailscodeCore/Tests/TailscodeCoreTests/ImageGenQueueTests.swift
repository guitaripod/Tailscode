import Foundation
import Testing

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

@testable import TailscodeCore

/// The queue against `scripts/mock-comfyui.py`, which lines jobs up, forgets them and goes quiet the
/// way the real machine does. Every case here is a way a picture used to be lost or painted twice.
@Suite("Picture queue against the mock", .enabled(if: MockComfy.available))
struct ImageGenQueueTests {
    @Test("One picture is painted, brought here, and written down as what made it")
    func one() async throws {
        try await PictureBench.run { bench in
            let job = try #require(bench.ask("a red door", seeds: [7]).first)
            let landing = try #require(await bench.landing(of: job.id))
            #expect(landing.picture.remoteName == job.expectedItem.id)
            #expect(landing.picture.seed == 7 && landing.picture.steps == 25)
            #expect(landing.picture.ask == job.ask)
            let frame = ImageGenAspect.square.pixels(.quick)
            #expect(landing.picture.width == frame.width && landing.picture.height == frame.height)
            #expect(landing.picture.seconds > 0.2 && landing.picture.seconds < 20)
            #expect(landing.left == 0)
            let bytes = try #require(FileManager.default.contents(atPath: landing.picture.path))
            #expect(bytes == landing.data)
            #expect(PNGHead.facts(bytes).recipe?.prompt == "a red door")
            #expect(PNGHead.facts(bytes).recipe?.seed == 7)
            #expect(bench.queue.jobs().isEmpty)
            #expect(bench.ledger.read(.jobs, as: [ImageGenJob].self) == nil)
            #expect(bench.queue.clock.measured(job.ask, on: job.endpoint) == landing.picture.seconds)
            let log = try await bench.log()
            #expect(log.posts == [job.remoteID])
        }
    }

    @Test("The wait is told as it goes: the steps, and the machine's own sketches")
    func told() async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "1.5"]) { bench in
            let job = try #require(bench.ask("a red door", seeds: [7]).first)
            #expect(await bench.landing(of: job.id) != nil)
            let steps = bench.events.compactMap { event -> Int? in
                if case .progressed(let job) = event { return job.progress?.step }
                return nil
            }
            #expect(steps.count > 3 && steps == steps.sorted())
            #expect(
                bench.events.contains {
                    if case .sketched(let job, let frame) = $0 {
                        return job.isPainting && frame.encoding == .jpeg
                    }
                    return false
                })
        }
    }

    @Test("Three at once are three jobs with three seeds, painted in the order they were asked for")
    func several() async throws {
        try await PictureBench.run { bench in
            let jobs = bench.ask("a red door", seeds: [1, 2, 3])
            #expect(jobs.map { $0.batch?.index } == [0, 1, 2])
            #expect(await bench.eventually { bench.queue.jobs().last?.ahead == 2 })
            #expect(await bench.eventually { bench.landings.count == 3 })
            #expect(bench.landings.map(\.picture.seed) == [1, 2, 3])
            #expect(bench.landings.map(\.left) == [2, 1, 0])
            #expect(Set(bench.landings.map(\.picture.path)).count == 3)
            let first = try #require(bench.landings.first?.job)
            #expect(
                bench.landings.map { $0.job.batch?.began } == [nil, first.startedAt, first.startedAt],
                "the others know when the first of them was begun")
            #expect(
                bench.landings.map { $0.job.expected == nil } == [true, false, false],
                "and from the first that came how long they will take")
            let log = try await bench.log()
            #expect(log.posts == jobs.map(\.remoteID))
        }
    }

    @Test("A picture stopped while it waits is never painted, and the others are left alone")
    func stopWaiting() async throws {
        try await PictureBench.run { bench in
            let jobs = bench.ask("a red door", seeds: [1, 2, 3])
            #expect(await bench.eventually { bench.queue.job(jobs[1].id)?.ahead == 1 })
            bench.queue.stop(jobs[1].id)
            #expect(await bench.eventually { bench.landings.count == 2 })
            #expect(bench.landings.map(\.picture.seed) == [1, 3])
            let log = try await bench.log()
            #expect(log.cancels == [jobs[1].remoteID])
            let painted = try await bench.client.holds(jobs[1].expectedItem)
            #expect(!painted)
        }
    }

    @Test("A picture stopped while it is painted stops there, on a new machine and an old one", arguments: ["0", "1"])
    func stopPainting(old: String) async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "20", "MOCK_OLD": old]) { bench in
            let jobs = bench.ask("a red door", seeds: [1, 2])
            #expect(await bench.eventually { bench.queue.job(jobs[0].id)?.isPainting == true })
            bench.queue.stopAll()
            #expect(bench.queue.jobs().isEmpty)
            #expect(await bench.eventually { (try? await bench.client.line()) == ImageGenLine(queue: [:]) })
            #expect(bench.landings.isEmpty)
        }
    }

    @Test("A stop keeps the app running until the machine has heard it")
    func stopHeard() async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "20"]) { bench in
            let holds = Holds()
            bench.queue.stayAwake {
                holds.begin()
                return { holds.end() }
            }
            let job = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.isPainting == true })
            #expect(holds.counts == (0, 0))
            bench.queue.stopAll()
            #expect(holds.counts.begun == 1)
            #expect(await bench.eventually { holds.counts == (1, 1) })
            let log = try await bench.log()
            #expect(log.cancels == [job.remoteID])
        }
    }

    @Test("An app closed while the machine paints finds the picture when it is opened again")
    func reopened() async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "1"]) { bench in
            let jobs = bench.ask("a red door", seeds: [1, 2])
            #expect(await bench.eventually { bench.queue.job(jobs[0].id)?.isPainting == true })
            bench.queue.rest()
            let reopened = bench.another()
            reopened.queue.resume()
            #expect(await reopened.eventually { reopened.landings.count == 2 })
            #expect(reopened.landings.map(\.picture.seed) == [1, 2])
            #expect(bench.landings.isEmpty)
            let log = try await bench.log()
            #expect(log.posts.count == 2)
        }
    }

    @Test("A picture finished before the machine restarted is found by its name")
    func foundByName() async throws {
        try await PictureBench.run { bench in
            let job = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.confirmed == true })
            bench.queue.rest()
            #expect(await bench.eventually { (try? await bench.client.holds(job.expectedItem)) == true })
            try await bench.tell("/mock/forget")
            let reopened = bench.another()
            reopened.queue.resume()
            #expect(await reopened.landing(of: job.id) != nil)
            let log = try await bench.log()
            #expect(log.posts.count == 1)
        }
    }

    @Test("A picture the machine dropped says so, and trying again paints it under a new name")
    func dropped() async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "3"]) { bench in
            let jobs = bench.ask("a red door", seeds: [1, 2])
            #expect(await bench.eventually { bench.queue.job(jobs[1].id)?.ahead == 1 })
            try await bench.tell("/mock/forget")
            #expect(await bench.eventually { bench.queue.job(jobs[1].id)?.failure != nil })
            #expect(
                bench.queue.job(jobs[1].id)?.failure == ImageGenJobWords.lost(machine: "127.0.0.1"))
            bench.queue.retry(jobs[1].id)
            #expect(bench.queue.job(jobs[1].id)?.remoteID != jobs[1].remoteID)
            let landing = try #require(await bench.landing(of: jobs[1].id))
            #expect(landing.picture.seed == 2)
        }
    }

    @Test("A machine that stops answering is waited for, and the picture still lands")
    func quiet() async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "1"]) { bench in
            let job = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.isPainting == true })
            try await bench.tell("/mock/silence", ["seconds": 2])
            #expect(await bench.eventually { bench.queue.job(job.id)?.silentSince != nil })
            #expect(await bench.landing(of: job.id) != nil)
        }
    }

    @Test("A machine that goes quiet as it is handed a photo is waited for, and not said to be receiving it")
    func quietAtTheDoor() async throws {
        try await PictureBench.run { bench in
            let first = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.landing(of: first.id) != nil)
            let photo = bench.photo("IMG_0002.png", shade: 90, in: "a")
            try await bench.tell("/mock/silence", ["seconds": 0.6])
            let job = try #require(
                bench.ask("make it night", seeds: [2], from: [ImageGenReference(path: photo)]).first)
            #expect(await bench.landing(of: job.id) != nil)
            let sending = bench.events.compactMap { event -> Bool? in
                guard case .moved(let moved) = event, moved.id == job.id, moved.phase == .sending,
                    moved.attempted == false
                else { return nil }
                return moved.progress?.stage == .sendingReference
            }
            #expect(sending.drop { !$0 } == [true, false], "only once it answered, and only once")
        }
    }

    @Test("A post nobody answered is looked for before it is sent again")
    func answeredByNobody() async throws {
        try await PictureBench.run { bench in
            var job = ImageGenJob(endpoint: bench.endpoint, ask: PictureBench.words("a red door"), seed: 4)
            job.attempted = true
            _ = try await bench.client.queue(
                ImageGenClient.graph(job.recipe, prefix: job.prefix), id: job.remoteID,
                clientID: job.clientID)
            bench.ledger.write([job], on: .jobs)
            let reopened = bench.another()
            reopened.queue.resume()
            #expect(await reopened.landing(of: job.id) != nil)
            let log = try await bench.log()
            #expect(log.posts == [job.remoteID])
        }
    }

    @Test("Two photos with one name stay two pictures, and one photo is sent once")
    func references() async throws {
        try await PictureBench.run { bench in
            let first = bench.photo("IMG_0001.png", shade: 40, in: "a")
            let second = bench.photo("IMG_0001.png", shade: 200, in: "b")
            for photo in [first, second, first] {
                bench.ask("make it night", seeds: [1], from: [ImageGenReference(path: photo)])
            }
            #expect(await bench.eventually { bench.landings.count == 3 })
            let uploads = try await bench.log().uploads
            #expect(uploads.count == 2 && Set(uploads).count == 2)
            let facts = bench.landings.map { PNGHead.facts($0.data).recipe?.references ?? [] }
            #expect(facts[0] == facts[2] && facts[0] != facts[1])
            #expect(bench.landings[0].picture.width == 64)
            #expect(bench.landings[0].picture.mode == .edit)
        }
    }

    @Test("A picture that starts from one the machine no longer has says which thing is missing")
    func referenceGone() async throws {
        try await PictureBench.run { bench in
            let gone = ImageGenReference(path: "", kept: ImageGenLibraryItem(filename: "gone.png"))
            let job = try #require(bench.ask("make it night", seeds: [1], from: [gone]).first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.failure != nil })
            #expect(
                bench.queue.job(job.id)?.failure
                    == ImageGenJobWords.referenceGone(machine: "127.0.0.1"))
            let log = try await bench.log()
            #expect(log.posts.isEmpty)
        }
    }

    @Test("What broke on the machine is said in its own words, and stays until it is put away")
    func broke() async throws {
        try await PictureBench.run { bench in
            try await bench.tell("/mock/fail", ["message": "the noise schedule is empty"])
            let job = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.failure != nil })
            #expect(bench.queue.job(job.id)?.failure == "KSampler failed: the noise schedule is empty")
            #expect(bench.another().queue.jobs().map(\.id) == [job.id])
            bench.queue.retry(job.id)
            #expect(await bench.landing(of: job.id) != nil)
        }
    }

    @Test("Trying again from a notice asks for everything that press did not get, and nothing else")
    func retriedFromTheNotice() async throws {
        try await PictureBench.run { bench in
            try await bench.tell("/mock/fail", ["message": "out of memory"])
            let other = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { bench.queue.job(other.id)?.failure != nil })
            try await bench.tell("/mock/fail", ["message": "out of memory"])
            let press = bench.ask("a blue door", seeds: [2, 3])
            #expect(await bench.eventually { bench.queue.job(press[0].id)?.failure != nil })
            let landed = try #require(await bench.landing(of: press[1].id))
            #expect(landed.failed == press[0].id, "what lands after it still says so")
            let failure = try #require(bench.queue.job(press[0].id).flatMap { ImageGenArrival(failed: $0) })
            #expect(bench.queue.job(behind: failure)?.id == press[0].id)
            #expect(bench.queue.job(behind: ImageGenArrival(landed))?.id == press[0].id)
            bench.queue.retry(arrival: failure.id)
            let late = try #require(await bench.landing(of: press[0].id))
            #expect(late.failed == nil)
            #expect(bench.queue.job(other.id)?.failure != nil, "another press is another notice")
        }
    }

    @Test("Closing the pane that asked leaves the picture to the Studio")
    func paneClosed() async throws {
        try await PictureBench.run { bench in
            let pane = PictureRecorder()
            bench.queue.listen("pane") { pane.hear($0) }
            let job = try #require(
                bench.queue.ask(PictureBench.words("a red door"), seeds: [1], on: bench.endpoint, owner: "pane").first)
            #expect(await bench.eventually { pane.events.contains { $0.job.confirmed } })
            bench.queue.leave("pane")
            #expect(await bench.landing(of: job.id) != nil)
            #expect(pane.landings.isEmpty)
        }
    }

    @Test("A failure whose pane is closed is still news, and one asked for again or put away is not")
    func failureChangesHands() async throws {
        try await PictureBench.run { bench in
            try await bench.tell("/mock/fail", ["message": "out of memory"])
            let words = PictureBench.words("a red door")
            let job = try #require(bench.queue.ask(words, seeds: [1], on: bench.endpoint, owner: "pane").first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.failure != nil })
            let failed = bench.recorder.events.count
            bench.queue.leave("pane")
            #expect(await bench.eventually { bench.recorder.events.count > failed })
            #expect(bench.recorder.events.dropFirst(failed).allSatisfy { $0.seenTo == nil })
            let left = bench.recorder.events.count
            try await bench.tell("/mock/fail", ["message": "out of memory"])
            bench.queue.retry(job.id)
            #expect(await bench.eventually { bench.recorder.events.dropFirst(left).contains { $0.seenTo?.id == job.id } })
            #expect(await bench.eventually { bench.queue.job(job.id)?.failure != nil })
            let again = bench.recorder.events.count
            bench.queue.stop(job.id)
            #expect(await bench.eventually { bench.recorder.events.dropFirst(again).contains { $0.seenTo?.id == job.id } })
        }
    }

    @Test("After a relaunch a pane that is back has what it asked for, and the Studio has the rest")
    func panesBack() async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "20"]) { bench in
            let back = ImageGenQueue.owner(of: PaneID(raw: "back"))
            let gone = ImageGenQueue.owner(of: PaneID(raw: "gone"))
            let words = PictureBench.words("a red door")
            for owner in [back, gone] {
                _ = bench.queue.ask(words, seeds: [1], on: bench.endpoint, owner: owner)
            }
            #expect(await bench.eventually { bench.queue.everything.allSatisfy(\.confirmed) })
            let asked = [back, gone].map { bench.queue.jobs(of: $0).map(\.id) }
            bench.queue.rest()
            let reopened = bench.another()
            reopened.queue.listen(back) { _ in }
            #expect(reopened.queue.jobs(of: back).map(\.id) == asked[0])
            reopened.queue.resume()
            #expect(reopened.queue.jobs(of: back).map(\.id) == asked[0])
            #expect(reopened.queue.jobs().map(\.id) == asked[1])
            reopened.queue.stopAll()
        }
    }

    @Test("A machine that turns the connection away is not waited for all day")
    func refused() async throws {
        let bench = PictureBench(endpoint: ImageGenEndpoint(host: "127.0.0.1", port: 1))
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door", seeds: [1]).first)
        #expect(await bench.eventually(20) { bench.queue.job(job.id)?.failure != nil })
        #expect(bench.queue.job(job.id)?.attempted == false)
    }
}

/// Everything that was heard, in order.
final class PictureRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var heard: [ImageGenQueueEvent] = []

    func hear(_ event: ImageGenQueueEvent) { lock.withLock { heard.append(event) } }

    var events: [ImageGenQueueEvent] { lock.withLock { heard } }

    var landings: [ImageGenLanding] {
        events.compactMap { event in
            if case .landed(let landing) = event { return landing }
            return nil
        }
    }
}

/// One queue with a folder of its own, listening to itself, pointed at a mock machine.
struct PictureBench: Sendable {
    let endpoint: ImageGenEndpoint
    let folder: URL
    let ledger: ImageGenLedger
    let queue: ImageGenQueue
    let recorder = PictureRecorder()

    init(endpoint: ImageGenEndpoint, folder: URL? = nil, waking: Double = 10) {
        self.endpoint = endpoint
        let folder =
            folder ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("image-queue-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.folder = folder
        ledger = ImageGenLedger(folder: folder.appendingPathComponent("ledger", isDirectory: true))
        var tempo = ImageGenQueue.Tempo()
        tempo.near = 0.1
        tempo.far = 0.2
        tempo.settled = 0.05
        tempo.silent = 0.2
        tempo.quiet = 0.5
        tempo.refused = 1
        tempo.waking = waking
        queue = ImageGenQueue(ledger: ledger, readiness: MediaReadiness(), tempo: tempo) { data, job in
            let url = folder.appendingPathComponent("\(job.remoteID).png")
            return (try? data.write(to: url)) == nil ? nil : url.path
        }
        queue.listen(ImageGenQueue.mainOwner) { [recorder] in recorder.hear($0) }
    }

    static func run(
        _ environment: [String: String] = [:], waking: Double = 10,
        _ body: @Sendable (PictureBench) async throws -> Void
    ) async throws {
        var env = ["MOCK_PAINT": "1", "MOCK_PACE": "0.05", "MOCK_RENDER_SECONDS": "0.4"]
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("image-queue-\(UUID().uuidString)", isDirectory: true)
        env["MOCK_OUTPUT"] = folder.appendingPathComponent("output").path
        env.merge(environment) { $1 }
        try await MockComfy.run(env) { endpoint in
            let bench = PictureBench(
                endpoint: ImageGenEndpoint(sharing: endpoint), folder: folder, waking: waking)
            defer { bench.clear() }
            try await body(bench)
        }
    }

    /// The same app opened a second time: the same notes, nothing else remembered.
    func another() -> PictureBench {
        PictureBench(endpoint: endpoint, folder: folder, waking: queue.tempo.waking)
    }

    func clear() {
        queue.rest()
        try? FileManager.default.removeItem(at: folder)
    }

    static func words(_ prompt: String, from references: [ImageGenReference] = []) -> ImageGenAsk {
        ImageGenAsk(prompt: prompt, size: .quick, references: references)
    }

    @discardableResult
    func ask(_ prompt: String, seeds: [UInt64], from references: [ImageGenReference] = [])
        -> [ImageGenJob]
    {
        queue.ask(Self.words(prompt, from: references), seeds: seeds, on: endpoint)
    }

    var client: ImageGenClient { ImageGenClient(endpoint: endpoint) }
    var events: [ImageGenQueueEvent] { recorder.events }
    var landings: [ImageGenLanding] { recorder.landings }

    func landing(of id: String) async -> ImageGenLanding? {
        _ = await eventually { landings.contains { $0.job.id == id } }
        return landings.first { $0.job.id == id }
    }

    func eventually(_ seconds: TimeInterval = 25, _ holds: () async -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await holds() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return await holds()
    }

    /// What the mock was asked for, by its own account.
    struct Log: Decodable {
        let posts: [String]
        let uploads: [String]
        let cancels: [String]
    }

    func log() async throws -> Log {
        let url = try #require(endpoint.url("/mock/log"))
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(Log.self, from: data)
    }

    func tell(_ path: String, _ body: [String: any Sendable] = [:]) async throws {
        var request = URLRequest(url: try #require(endpoint.url(path)))
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await URLSession.shared.data(for: request)
    }

    /// A small flat PNG, painted by the same python the mock runs on.
    func photo(_ name: String, shade: Int, in place: String) -> String {
        let directory = folder.appendingPathComponent(place, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent(name).path
        let paint = Process()
        paint.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        paint.arguments = [
            "python3", "-c",
            "import sys; from PIL import Image; Image.new('RGB', (64, 48), (int(sys.argv[2]),) * 3).save(sys.argv[1])",
            path, "\(shade)",
        ]
        try? paint.run()
        paint.waitUntilExit()
        return path
    }
}

/// How often the app was kept running, and how often it was let go.
private final class Holds: @unchecked Sendable {
    private let lock = NSLock()
    private var begun = 0
    private var ended = 0

    var counts: (begun: Int, ended: Int) { lock.withLock { (begun, ended) } }
    func begin() { lock.withLock { begun += 1 } }
    func end() { lock.withLock { ended += 1 } }
}
