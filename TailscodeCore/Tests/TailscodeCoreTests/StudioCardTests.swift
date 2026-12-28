import Foundation
import Testing

@testable import TailscodeCore

@Suite("What a device shows of the Studio outside the app")
struct StudioCardTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let arch = ImageGenEndpoint(host: "arch")
    private let mac = ImageGenEndpoint(host: "mac")

    private func job(
        _ words: String, on endpoint: ImageGenEndpoint? = nil, began: TimeInterval? = nil,
        takes expected: TimeInterval? = 15, phase: ImageGenJob.Phase = .waiting(ahead: 1)
    ) -> ImageGenJob {
        var job = ImageGenJob(
            endpoint: endpoint ?? arch, ask: ImageGenAsk(prompt: words), seed: 1, askedAt: now,
            expected: expected, phase: phase)
        if let began {
            job.startedAt = now.addingTimeInterval(-began)
            job.phase = .painting
        }
        return job
    }

    private func clip(_ walk: (inout ForgeJob) -> Void = { _ in }, takes expected: TimeInterval? = nil) -> ForgeJob {
        var job = ForgeJob(recipe: ForgeRecipe(prompt: "a train"), expected: expected)
        walk(&job)
        return job
    }

    @Test("a card is about the picture being painted, and counts down to the last of them")
    func aPicture() throws {
        var painting = job("a lighthouse", began: 5)
        painting.progress = ImageGenProgress(stage: .painting, step: 4, steps: 8)
        let card = try #require(
            StudioCard(pictures: ImageGenOverview([job("next"), painting, job("after")]), now: now))
        #expect(card.words == "a lighthouse")
        #expect(card.doing == "Painting")
        #expect(card.machine == "arch")
        #expect(card.more == 2)
        #expect(card.reached == nil, "the bar is drawn from the clock")
        #expect(card.span == now.addingTimeInterval(-5)...now.addingTimeInterval(40))
        #expect(card.staleAt(now: now) == now.addingTimeInterval(44))
        let alone = try #require(StudioCard(pictures: ImageGenOverview([painting]), now: now))
        #expect(alone.span == now.addingTimeInterval(-5)...now.addingTimeInterval(10))
    }

    @Test("the bar of a press that asked for several runs once, from the first of them to the last")
    func severalOfAPress() throws {
        var third = job("a lighthouse", began: 2)
        third.batch = ImageGenBatch(
            id: "press", index: 2, of: 4, landed: 2, began: now.addingTimeInterval(-32))
        var fourth = job("a lighthouse")
        fourth.batch = third.batch
        let card = try #require(StudioCard(pictures: ImageGenOverview([third, fourth]), now: now))
        #expect(card.span == now.addingTimeInterval(-32)...now.addingTimeInterval(28))
        let between = try #require(StudioCard(pictures: ImageGenOverview([fourth])))
        #expect(between.since == nil, "nothing is drawn of one the machine has not begun")
    }

    @Test("two machines work side by side, so the slower of them says when all of it is here")
    func onTwoMachines() throws {
        let pictures = ImageGenOverview([
            job("one", began: 5), job("two"), job("elsewhere", on: mac, began: 5, takes: 60),
        ])
        #expect(pictures.due == now.addingTimeInterval(55))
        #expect(
            ImageGenOverview([job("one", began: 5), job("elsewhere", on: mac)]).due == nil,
            "one of them has not begun")
    }

    @Test("one nobody has timed yet shows how far it is, in tenths, so it is not written again every step")
    func aPictureNobodyTimed() throws {
        var painting = job("a lighthouse", began: 5, takes: nil)
        painting.progress = ImageGenProgress(stage: .painting, step: 5, steps: 8)
        let card = try #require(StudioCard(pictures: ImageGenOverview([painting])))
        #expect(card.reached == 0.6)
        #expect(card.span == nil)
        #expect(card.staleAt(now: now) == now.addingTimeInterval(120))
        #expect(card.more == 0)
    }

    @Test("a guess that has passed is dropped for how far it is, and never counted as there")
    func late() throws {
        var painting = job("a lighthouse", began: 40)
        painting.progress = ImageGenProgress(stage: .painting, step: 5, steps: 8)
        let card = try #require(StudioCard(pictures: ImageGenOverview([painting]), now: now))
        #expect(card.isLate == true)
        #expect(card.due == nil && card.span == nil && card.ringSpan == nil)
        #expect(card.reached == 0.6)
        #expect(card.since == now.addingTimeInterval(-40), "how long it has been is still true")
        #expect(card.ending == nil)
        let early = try #require(
            StudioCard(pictures: ImageGenOverview([painting]), now: now.addingTimeInterval(-30)))
        #expect(early.isLate == false && early.due != nil && early.reached == nil)
    }

    @Test("where a server says when it is over, silence is not taken for an ending")
    func watched() throws {
        let painting = job("a lighthouse", began: 5)
        let card = try #require(
            StudioCard(pictures: ImageGenOverview([painting]), isWatched: true, now: now))
        #expect(card.staleAt(now: now) == now.addingTimeInterval(610))
        let late = try #require(
            StudioCard(pictures: ImageGenOverview([job("a cat", began: 40)]), isWatched: true, now: now))
        #expect(late.staleAt(now: now) == now.addingTimeInterval(600))
    }

    @Test("one on its way to a machine that is asleep says so once that is what it is waiting for")
    func aPictureBeingSent() throws {
        let sending = job("a lighthouse", phase: .sending)
        let due = try #require(StudioCard.changes(after: sending))
        #expect(due > now && due < now.addingTimeInterval(10))
        let early = try #require(StudioCard(pictures: ImageGenOverview([sending]), now: now))
        let later = try #require(StudioCard(pictures: ImageGenOverview([sending]), now: due))
        #expect(early.doing == sending.line(now: now))
        #expect(later.doing == sending.line(now: due))
        #expect(early.doing != later.doing, "nobody says anything between the two, so it is looked at again")
        #expect(early.place == "arch")
        #expect(later.place == nil, "being woken names the machine already")
        #expect(StudioCard.changes(after: job("a lighthouse")) == nil)
        #expect(StudioCard.changes(after: nil) == nil)
    }

    @Test("a brief of several pages still fits on the card the system takes")
    func aLongBrief() throws {
        let brief = String(repeating: "A lighthouse at dusk — “föhn” light.\n", count: 140)
        let card = try #require(StudioCard(pictures: ImageGenOverview([job(brief, began: 1)])))
        #expect(brief.count > 5_000)
        #expect(try JSONEncoder().encode(card).count < 1_024)
        #expect(card.words.hasPrefix("A lighthouse at dusk") && !card.words.contains("\n"))
    }

    @Test("a clip has the card once no picture is out, and is counted while one is")
    func aClip() throws {
        let rendering = clip {
            $0.submitting()
            $0.accepted(promptID: "p", nodes: 28)
            $0.saw(.progressed("p", census: ForgeCensus(finished: 7, total: 28, running: "pass1")))
        }
        #expect(StudioCard(pictures: ImageGenOverview([]), clip: clip()) == nil, "a draft is not work")
        let alone = try #require(
            StudioCard(pictures: ImageGenOverview([]), clip: rendering, clipMachine: "arch"))
        #expect(alone.isClip)
        #expect(alone.words == "a train")
        #expect(alone.doing == "Rendering", "what the machine is at, not the words a second time")
        #expect(alone.reached == 0.2)
        #expect(alone.since != nil, "the first that is heard of it is when it began")
        let sent = clip { $0.submitting() }
        #expect(StudioCard(pictures: ImageGenOverview([]), clip: sent, clipMachine: "arch")?.doing == "Waking arch")
        let queued = clip {
            $0.submitting()
            $0.accepted(promptID: "p", queued: 2)
        }
        #expect(StudioCard(pictures: ImageGenOverview([]), clip: queued, clipMachine: "arch")?.doing == queued.subtitle)
        let beside = try #require(
            StudioCard(pictures: ImageGenOverview([job("a cat", began: 1)]), clip: rendering))
        #expect(!beside.isClip)
        #expect(beside.more == 1)
        #expect(StudioCard(pictures: ImageGenOverview([])) == nil)
    }

    @Test("what landed with nobody looking stands on the card as settled, with nothing left to count")
    func settled() throws {
        let done = job("a lighthouse\nat dusk", began: 14)
        let picture = ImageGenPicture(
            path: "/tmp/a.png", prompt: "a lighthouse", engine: .fast, mode: .generate, aspect: .square,
            seconds: 14, seed: 1, steps: 8)
        let arrival = ImageGenArrival(ImageGenLanding(job: done, picture: picture, data: Data(), left: 0))
        let card = StudioCard(arrival)
        let ending = try #require(card.ending)
        #expect(ending == .init(id: arrival.id, note: arrival.body, isFailure: false))
        #expect(card.words == "a lighthouse")
        #expect(card.doing == "Picture ready")
        #expect(card.span == nil)
        #expect(card.more == 0)
        #expect(card.place == nil)
        let read = try JSONDecoder().decode(StudioCard.self, from: JSONEncoder().encode(card))
        #expect(read == card, "the next process takes it over as it stands")
        let work = try #require(StudioCard(pictures: ImageGenOverview([done])))
        #expect(work.ending == nil)
    }

    @Test("one that did not arrive says why, and as much of it as fits")
    func settledWithoutAPicture() throws {
        let long = String(repeating: "no room left ", count: 400)
        let failed = try #require(ImageGenArrival(failed: job("a cat", phase: .failed(long))))
        let card = StudioCard(failed)
        #expect(card.ending?.isFailure == true)
        #expect(card.doing == "A picture did not arrive")
        #expect(try JSONEncoder().encode(card).count < 1_024)
        let landed = try #require(
            ForgeArrival(
                clip {
                    $0.submitting()
                    $0.delivered(ForgeAsset(filename: "a.mp4"))
                }, on: "arch"))
        #expect(StudioCard(landed).isClip)
        #expect(StudioCard(landed).ending?.isFailure == false)
        let broken = try #require(ForgeArrival(clip { $0.failed("out of memory") }, on: "arch"))
        #expect(StudioCard(broken).ending == .init(id: broken.id, note: "out of memory", isFailure: true))
    }
}
