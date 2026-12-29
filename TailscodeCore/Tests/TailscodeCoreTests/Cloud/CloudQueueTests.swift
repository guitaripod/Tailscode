import Foundation
import Testing

@testable import TailscodeCore

@Suite("Pictures from the cloud, through the queue")
struct CloudQueueTests {
    @Test("One is painted, kept in a folder nothing clears, and only then is the server's copy let go")
    func one() async throws {
        let bench = CloudBench(PretendCloud())
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door", size: .twoK).first)
        #expect(job.expected == 15, "until one was timed here, the catalog says how long it takes")
        #expect(await bench.eventually { bench.landings.count == 1 })
        let picture = try #require(bench.landings.first?.picture)
        #expect(picture.path.hasSuffix("/cloud/\(job.prefix).jpg"))
        #expect(picture.width == 1024 && picture.height == 768)
        #expect(picture.cloud == CloudMade(tile: job.expectedItem.id, maker: "Google", model: "standard", size: .twoK, counted: 2))
        #expect(picture.steps == nil && picture.remoteName == nil)
        #expect(ImageGenExhibit.made(picture).id == job.expectedItem.id, "the tile keeps its name")
        #expect(bench.shelf.pictures == [picture])
        #expect(await bench.eventually { await bench.cloud.calls.last == .forget(job.remoteID) })
        #expect(await bench.cloud.calls == [.paint(job.remoteID), .fetch, .forget(job.remoteID)])
        #expect(bench.queue.jobs().isEmpty)
        #expect(bench.queue.clock.measured(job.ask, on: .cloud) != nil, "and from now on this device knows")
    }

    @Test("Several are one after another, never two at a time")
    func several() async throws {
        let bench = CloudBench(PretendCloud(takes: 0.05))
        defer { bench.clear() }
        let jobs = bench.ask("a red door", count: 3)
        #expect(await bench.eventually { bench.landings.count == 3 })
        #expect(bench.landings.map(\.job.id) == jobs.map(\.id))
        #expect(bench.landings.map(\.left) == [2, 1, 0])
        #expect(await !bench.cloud.overlapped)
        #expect(Set(bench.shelf.pictures.map(\.name)).count == 3)
    }

    @Test("A request that was cut off is asked after by its name and never made twice")
    func cutOff() async throws {
        let bench = CloudBench(PretendCloud(paints: [.silent], collects: [.silent, .stillPainting, PretendCloud.painted]))
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door").first)
        #expect(await bench.eventually { bench.landings.count == 1 })
        let name = job.remoteID
        #expect(await bench.cloud.calls.prefix(4) == [.paint(name), .collect(name), .collect(name), .collect(name)])
        #expect(bench.queue.clock.measured(job.ask, on: .cloud) == nil, "a wait with a hole in it teaches nothing")
    }

    @Test("One the server never heard of is asked for again under the same name")
    func neverArrived() async throws {
        let bench = CloudBench(PretendCloud(paints: [.silent, PretendCloud.painted], collects: [.unknown]))
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door").first)
        #expect(await bench.eventually { bench.landings.count == 1 })
        let name = job.remoteID
        #expect(await bench.cloud.calls.prefix(3) == [.paint(name), .collect(name), .paint(name)])
    }

    @Test("An app closed while it was painted finds it when it is opened again")
    func reopened() async throws {
        let first = CloudBench(PretendCloud(takes: 30))
        defer { first.clear() }
        let job = try #require(first.ask("a red door").first)
        #expect(await first.eventually { await first.cloud.calls == [.paint(job.remoteID)] }, "written down before it left")
        #expect(first.queue.job(job.id)?.canStop == false, "it is made and counted by now, so there is nothing to stop")
        first.queue.rest()
        let second = CloudBench(PretendCloud(collects: [.stillPainting, PretendCloud.painted]), in: first.folder)
        second.queue.resume()
        #expect(await second.eventually { second.landings.count == 1 })
        #expect(second.landings.first?.job.id == job.id)
        #expect(await second.cloud.calls.prefix(2) == [.collect(job.remoteID), .collect(job.remoteID)])
        #expect(await second.cloud.orders.isEmpty)
    }

    @Test("A refusal ends it with a reason, and trying again is a new request")
    func refused() async throws {
        let bench = CloudBench(PretendCloud(paints: [.refused(CloudRefusal(.words, reason: "sexual"))]))
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door").first)
        #expect(await bench.eventually { bench.queue.job(job.id)?.refusal != nil })
        let failed = try #require(bench.queue.job(job.id))
        #expect(failed.refusal == CloudRefusal(.words, reason: "sexual") && !failed.isOut)
        #expect(failed.failure == failed.refusal?.title)
        let isWritten = await bench.eventually {
            bench.ledger.read(.jobs, as: [ImageGenJob].self)?.first?.refusal == failed.refusal
        }
        #expect(isWritten, "and it is still known after the app was closed")
        bench.queue.retry(job.id)
        #expect(bench.queue.job(job.id)?.refusal == nil)
        #expect(await bench.eventually { bench.landings.count == 1 })
        #expect(await bench.cloud.orders.map(\.name).count == 2)
        #expect(await bench.cloud.orders[1].name != job.remoteID)
    }

    @Test("Trying again after silence looks for the picture first")
    func silentThenAgain() async throws {
        let quiet = [CloudAnswer](repeating: .silent, count: 60)
        let bench = CloudBench(PretendCloud(paints: [.silent], collects: quiet))
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door").first)
        #expect(await bench.eventually { bench.queue.job(job.id)?.refusal?.kind == .silent })
        let before = await bench.cloud.calls.count
        bench.queue.retry(job.id)
        #expect(await bench.eventually { await bench.cloud.calls.count > before })
        #expect(await bench.cloud.calls[before] == .collect(job.remoteID))
    }

    @Test("Without a network it can be stopped, because nothing left the device")
    func unreachedCanStop() async throws {
        let bench = CloudBench(PretendCloud(paints: [CloudAnswer](repeating: .unreached, count: 4_000)), givesUpAfter: 600)
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door").first)
        #expect(await bench.eventually { bench.queue.job(job.id)?.silentSince != nil && bench.queue.job(job.id)?.canStop == true })
        #expect(await bench.eventually {
            bench.queue.stop(job.id)
            return bench.queue.out.isEmpty
        })
        #expect(bench.landings.isEmpty)
    }

    @Test("Without a network it gives up sooner")
    func unreached() async throws {
        let bench = CloudBench(PretendCloud(paints: [CloudAnswer](repeating: .unreached, count: 400)))
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door").first)
        #expect(await bench.eventually { bench.queue.job(job.id)?.refusal?.kind == .silent })
        #expect(bench.queue.job(job.id)?.attempted == false)
        #expect(await !bench.cloud.calls.contains(.collect(job.remoteID)))
    }

    @Test("Another of this person's being painted elsewhere is waited for")
    func busy() async throws {
        let bench = CloudBench(PretendCloud(paints: [.busy, .busy, PretendCloud.painted]))
        defer { bench.clear() }
        _ = bench.ask("a red door")
        #expect(await bench.eventually { bench.landings.count == 1 })
        #expect(await bench.cloud.orders.count == 3)
        #expect(await Set(bench.cloud.orders.map(\.name)).count == 1)
    }

    @Test("One a computer could not make moves to the cloud and keeps its tile, and the computer is told")
    func moved() async throws {
        let bench = CloudBench(PretendCloud())
        defer { bench.clear() }
        let away = ImageGenEndpoint(address: "http://127.0.0.1:9")
        var ask = ImageGenAsk(prompt: "a red door", negative: "people", aspect: .wide)
        let job = try #require(bench.queue.ask(ask, seeds: [7], on: away).first)
        ask.cloud = .oneK
        bench.queue.move(job.id, to: .cloud, as: ask)
        #expect(bench.queue.job(job.id)?.endpoint == .cloud)
        #expect(await bench.eventually { bench.landings.count == 1 })
        #expect(bench.landings.first?.job.id == job.id)
        let order = try #require(await bench.cloud.orders.first)
        #expect(order.words == "a red door\n\nLeave out: people")
        #expect(order.aspect == .wide)
        #expect(bench.landings.first?.picture.ask?.prompt == "a red door", "the words stay the person's own")
    }

    @Test("One the day had no room for waits and holds up nobody")
    func postponed() async throws {
        let full = CloudRefusal(.full, until: Date().addingTimeInterval(0.6))
        let bench = CloudBench(PretendCloud(paints: [.refused(full)]))
        defer { bench.clear() }
        let first = try #require(bench.ask("a red door").first)
        #expect(await bench.eventually { bench.queue.job(first.id)?.refusal == full })
        bench.queue.postpone(first.id, until: Date().addingTimeInterval(3_600))
        #expect(bench.queue.out.isEmpty && bench.queue.postponed.count == 1)
        #expect(ImageGenOverview(bench.queue.everything).isIdle, "nothing outside the app says it is at work")
        let second = try #require(bench.ask("a blue door").first)
        #expect(await bench.eventually { bench.landings.count == 1 })
        #expect(bench.landings.first?.job.id == second.id)
        #expect(bench.queue.postponed.map(\.id) == [first.id])
    }

    @Test("What waits for Cloud to open is painted when it does, and not before")
    func opens() async throws {
        let bench = CloudBench(PretendCloud(paints: [.refused(CloudRefusal(.full, until: Date()))]))
        defer { bench.clear() }
        let job = try #require(bench.ask("a red door").first)
        #expect(await bench.eventually { bench.queue.job(job.id)?.refusal?.kind == .full })
        let opening = Date().addingTimeInterval(0.3)
        bench.queue.postpone(job.id, until: opening)
        #expect(await bench.eventually { bench.landings.count == 1 })
        let landing = try #require(bench.landings.first)
        #expect(landing.job.id == job.id && landing.picture.madeAt >= opening)
    }

    @Test("What was postponed is told when Cloud opens, by a notice that needs nobody awake")
    func postponedForecast() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var job = ImageGenJob(endpoint: .cloud, ask: ImageGenAsk(prompt: "a red door", cloud: .oneK), seed: 1, askedAt: now)
        job.notBefore = now.addingTimeInterval(3_600)
        let plans = StudioForecast.plan([job], left: now, now: now)
        #expect(plans.map(\.news) == [.opens] && plans.first?.at == job.notBefore)
        #expect(job.waitingLine(now: now) == CloudWords.opens(at: now.addingTimeInterval(3_600), now: now))
    }

    @Test("Without anybody to paint, what is asked stays where it is until there is")
    func noPainter() async throws {
        let bench = CloudBench(PretendCloud())
        defer { bench.clear() }
        bench.queue.paint(with: nil)
        let job = try #require(bench.ask("a red door").first)
        try await Task.sleep(nanoseconds: 60_000_000)
        #expect(bench.queue.job(job.id)?.phase == .sending)
        bench.queue.paint(with: bench.cloud, catalog: CloudBench.catalog)
        #expect(await bench.eventually { bench.landings.count == 1 })
    }

    @Test("The wait is told in the time that is left, and holds still once that has passed")
    func told() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var job = ImageGenJob(
            endpoint: .cloud, ask: ImageGenAsk(prompt: "a red door", cloud: .oneK), seed: 1, askedAt: now, expected: 11,
            phase: .painting)
        job.startedAt = now
        #expect(job.waitingLine(now: now.addingTimeInterval(2)).contains("9"))
        #expect(job.reached(now: now.addingTimeInterval(5.5)) == 0.5)
        #expect(job.waitingLine(now: now.addingTimeInterval(30)) == CloudWords.painting)
        #expect(job.reached(now: now.addingTimeInterval(30)) == 0.95)
    }
}
