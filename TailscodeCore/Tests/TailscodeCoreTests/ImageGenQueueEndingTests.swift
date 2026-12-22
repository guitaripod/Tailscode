import Foundation
import Testing

@testable import TailscodeCore

/// What becomes of a picture nobody wants any more, and of one that was not heard of for a while.
@Suite("Pictures that end in some other way than landing, against the mock", .enabled(if: MockComfy.available))
struct ImageGenQueueEndingTests {
    @Test("One the machine took without saying so is taken off it when it is stopped")
    func stoppedBeforeAnAnswer() async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "20"]) { bench in
            try await bench.tell("/mock/lose", ["seconds": 2])
            let job = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { (try? await bench.log().posts) == [job.remoteID] })
            #expect(bench.queue.job(job.id)?.confirmed == false)
            bench.queue.stop(job.id)
            #expect(await bench.eventually { (try? await bench.log().cancels.contains(job.remoteID)) == true })
            #expect(await bench.eventually { (try? await bench.client.line()) == ImageGenLine(queue: [:]) })
            let painted = try await bench.client.holds(job.expectedItem)
            #expect(!painted)
        }
    }

    @Test("Letting go of a failure nobody was sure of takes it off the machine too")
    func putAwayBeforeAnAnswer() async throws {
        try await PictureBench.run(["MOCK_RENDER_SECONDS": "20"]) { bench in
            var job = ImageGenJob(
                endpoint: bench.endpoint, ask: PictureBench.words("a red door"), seed: 4,
                phase: .failed("not answering"))
            job.attempted = true
            _ = try await bench.client.queue(
                ImageGenClient.graph(job.recipe, prefix: job.prefix), id: job.remoteID,
                clientID: job.clientID)
            bench.ledger.write([job], on: .jobs)
            let reopened = bench.another()
            reopened.queue.putAway(job.id)
            #expect(await reopened.eventually { (try? await reopened.log().cancels) == [job.remoteID] })
            #expect(reopened.queue.everything.isEmpty)
        }
    }

    @Test("One stopped while its file is being written leaves no file and is not announced")
    func stoppedWhileLanding() async throws {
        try await PictureBench.run { bench in
            let written = Written()
            let queue = ImageGenQueue(
                ledger: ImageGenLedger(folder: bench.folder.appendingPathComponent("other", isDirectory: true)),
                readiness: MediaReadiness(), tempo: bench.queue.tempo
            ) { data, job in
                let url = bench.folder.appendingPathComponent("late-\(job.remoteID).png")
                try? data.write(to: url)
                written.note(url.path, for: job.id)
                return url.path
            }
            defer { queue.rest() }
            written.before = { queue.stop($0) }
            let heard = PictureRecorder()
            queue.listen(ImageGenQueue.mainOwner) { heard.hear($0) }
            let job = try #require(
                queue.ask(PictureBench.words("a red door"), seeds: [1], on: bench.endpoint).first)
            #expect(await bench.eventually { written.path != nil })
            let path = try #require(written.path)
            #expect(await bench.eventually { !FileManager.default.fileExists(atPath: path) })
            #expect(heard.landings.isEmpty && queue.everything.isEmpty)
            #expect(
                await bench.eventually {
                    heard.events.contains {
                        if case .removed(let gone) = $0 { return gone.id == job.id }
                        return false
                    }
                })
        }
    }

    @Test("One asked for days ago is not given up on because its machine is only just waking")
    func wokenAfterDays() async throws {
        try await PictureBench.run { bench in
            let job = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.confirmed == true })
            bench.queue.rest()
            #expect(await bench.eventually { (try? await bench.client.holds(job.expectedItem)) == true })
            var old = try #require(bench.ledger.read(.jobs, as: [ImageGenJob].self)?.first)
            old.askedAt = Date().addingTimeInterval(-2 * 86_400)
            bench.ledger.write([old], on: .jobs)
            try await bench.tell("/mock/silence", ["seconds": 1.5])
            let reopened = bench.another()
            reopened.queue.resume()
            #expect(await reopened.eventually { reopened.queue.job(job.id)?.silentSince != nil })
            #expect(await reopened.landing(of: job.id) != nil)
        }
    }

    @Test(
        "One the machine has and cannot hand over is given up on, and the reason said",
        arguments: [200, 502])
    func neverHandedOver(status: Int) async throws {
        try await PictureBench.run(waking: 1) { bench in
            try await bench.tell("/mock/files", ["status": status])
            let job = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.failure != nil })
            #expect(
                bench.queue.job(job.id)?.failure == ImageGenJobWords.fileGone(machine: "127.0.0.1"))
            #expect(bench.landings.isEmpty)
            try await bench.tell("/mock/files")
            bench.queue.retry(job.id)
            #expect(await bench.landing(of: job.id) != nil, "and another try still can")
        }
    }

    @Test("One asked for days ago is given up on by a machine that answers all but for its file")
    func daysOldAndNeverHandedOver() async throws {
        try await PictureBench.run(waking: 1) { bench in
            let job = try #require(bench.ask("a red door", seeds: [1]).first)
            #expect(await bench.eventually { bench.queue.job(job.id)?.confirmed == true })
            bench.queue.rest()
            #expect(await bench.eventually { (try? await bench.client.holds(job.expectedItem)) == true })
            var old = try #require(bench.ledger.read(.jobs, as: [ImageGenJob].self)?.first)
            old.askedAt = Date().addingTimeInterval(-2 * 86_400)
            bench.ledger.write([old], on: .jobs)
            try await bench.tell("/mock/forget")
            try await bench.tell("/mock/files", ["status": 502])
            let reopened = bench.another()
            reopened.queue.resume()
            #expect(await reopened.eventually { reopened.queue.job(job.id)?.failure != nil })
        }
    }

    @Test("An edit can be asked for again after its photo has left this device, with nothing sent twice")
    func againWithoutThePhoto() async throws {
        try await PictureBench.run { bench in
            let photo = bench.photo("IMG_0001.png", shade: 40, in: "a")
            let first = try #require(
                bench.ask("make it night", seeds: [1], from: [ImageGenReference(path: photo)]).first)
            let made = try #require(await bench.landing(of: first.id)).picture
            let ask = try #require(made.ask)
            let reference = try #require(ask.references.first)
            #expect(reference.path == photo && reference.kept?.folder == .input)
            #expect(reference.name == "IMG_0001.png", "it is called what its owner calls it")
            try FileManager.default.removeItem(atPath: photo)
            let again = try #require(bench.queue.ask(ask, seeds: [2], on: bench.endpoint).first)
            #expect(await bench.landing(of: again.id) != nil)
            let log = try await bench.log()
            #expect(log.uploads.count == 1)
        }
    }
}

/// What nobody has answered does not stay for ever.
@Suite("Failures left alone")
struct ImageGenForgottenFailureTests {
    @Test("A failure is kept for a week, by an app opened every day and by one that never closes")
    func forgotten() {
        let bench = PictureBench(endpoint: ImageGenEndpoint(host: "127.0.0.1", port: 1))
        defer { bench.clear() }
        func failure(days: Double) -> ImageGenJob {
            ImageGenJob(
                endpoint: bench.endpoint, ask: PictureBench.words("a red door"), seed: 1,
                askedAt: Date().addingTimeInterval(-days * 86_400), phase: .failed("out of memory"))
        }
        let recent = failure(days: 6)
        bench.ledger.write([failure(days: 8), recent], on: .jobs)
        let reopened = bench.another()
        #expect(reopened.queue.everything.map(\.id) == [recent.id])
        reopened.queue.tidy()
        #expect(reopened.queue.everything.map(\.id) == [recent.id])
        reopened.queue.tidy(now: Date().addingTimeInterval(2 * 86_400))
        #expect(reopened.queue.everything.isEmpty)
        #expect(reopened.ledger.read(.jobs, as: [ImageGenJob].self) == nil)
    }
}

/// Where the queue's own way of keeping a file put it, and what to do first.
private final class Written: @unchecked Sendable {
    private let lock = NSLock()
    private var held: String?
    private var first: (@Sendable (String) -> Void)?

    var path: String? { lock.withLock { held } }
    var before: (@Sendable (String) -> Void)? {
        get { lock.withLock { first } }
        set { lock.withLock { first = newValue } }
    }

    func note(_ path: String, for id: String) {
        before?(id)
        lock.withLock { held = path }
    }
}
