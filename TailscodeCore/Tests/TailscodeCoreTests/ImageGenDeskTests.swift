import Foundation
import Testing

@testable import TailscodeCore

/// Hands a desk what a queue would say, without a queue.
private struct DeskBench {
    static let arch = ImageGenEndpoint(host: "arch")
    var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: arch))
    private var clock = Date(timeIntervalSince1970: 1_000)

    mutating func ask(_ words: String, count: Int = 1, references: [ImageGenReference] = [])
        -> [ImageGenJob]
    {
        clock += 10
        let press = ImageGenJob.mint()
        let jobs = (0..<count).map { index in
            ImageGenJob(
                endpoint: Self.arch, ask: ImageGenAsk(prompt: words, references: references),
                seed: UInt64(index + 1), askedAt: clock,
                batch: count > 1 ? ImageGenBatch(id: press, index: index, of: count) : nil)
        }
        desk.sent(jobs)
        return jobs
    }

    @discardableResult
    mutating func land(_ job: ImageGenJob, left: Int = 0) -> ImageGenDesk.News {
        desk.take(.landed(ImageGenLanding(job: job, picture: Self.picture(job), data: Data(), left: left)))
    }

    static func picture(_ job: ImageGenJob) -> ImageGenPicture {
        ImageGenPicture(
            path: "/tmp/\(job.id).png", prompt: job.ask.prompt, engine: job.ask.engine,
            mode: job.ask.mode, aspect: job.ask.aspect, seconds: 12, seed: job.seed, madeAt: job.askedAt,
            remoteName: job.expectedItem.id, ask: job.ask, machine: job.endpoint.address)
    }

    mutating func fail(_ job: ImageGenJob, _ reason: String = "out of memory") {
        var failed = job
        failed.phase = .failed(reason)
        _ = desk.take(.failed(failed))
    }
}

/// A brief that leaves its box when it is sent, and what brings it back.
@Suite struct ImageGenSentBriefTests {
    private static let photo = ImageGenReference(path: "/tmp/fox.jpg")

    @Test func whatWasSentLeavesTheBriefAndTheChoicesStay() {
        var bench = DeskBench()
        bench.desk.slot.setAspect(.landscape)
        bench.desk.slot.promptDraft = "  a fox in snow\n"
        _ = bench.desk.attach(Self.photo)
        let ask = bench.desk.ask(bench.desk.slot.promptDraft)
        let answer1 = bench.desk.spend(ask)
        #expect(answer1)
        #expect(bench.desk.slot.promptDraft.isEmpty && bench.desk.slot.references.isEmpty)
        #expect(bench.desk.slot.aspect == .landscape)
        #expect(bench.desk.draft().isEmpty, "a relaunch does not bring back what was sent")
    }

    @Test func aBriefChangedSinceIsNotCleared() {
        var bench = DeskBench()
        bench.desk.slot.promptDraft = "a fox"
        let ask = bench.desk.ask("a fox")
        bench.desk.slot.promptDraft = "a heron"
        let answer2 = bench.desk.spend(ask)
        #expect(!answer2)
        #expect(bench.desk.slot.promptDraft == "a heron")
        bench.desk.slot.promptDraft = "a fox"
        _ = bench.desk.attach(Self.photo)
        let answer3 = bench.desk.spend(ask)
        #expect(!answer3, "the same words over another picture are another brief")
        #expect(bench.desk.slot.references == [Self.photo])
    }

    @Test func aStoppedRenderGivesItsBriefBackToAnEmptyBox() {
        var bench = DeskBench()
        let job = bench.ask("make it winter", references: [Self.photo])[0]
        _ = bench.desk.take(.removed(job))
        let answer4 = bench.desk.giveBack(job)
        #expect(answer4)
        #expect(bench.desk.slot.promptDraft == "make it winter")
        #expect(bench.desk.slot.references == [Self.photo])
    }

    @Test func aStoppedRenderNeverWritesOverTheNextBrief() {
        var bench = DeskBench()
        let job = bench.ask("a fox")[0]
        _ = bench.desk.take(.removed(job))
        bench.desk.slot.promptDraft = "a heron"
        let answer5 = bench.desk.giveBack(job)
        #expect(!answer5)
        bench.desk.slot.promptDraft = ""
        _ = bench.desk.attach(Self.photo)
        let answer6 = bench.desk.giveBack(job)
        #expect(!answer6)
        #expect(bench.desk.slot.promptDraft.isEmpty)
    }

    @Test func oneOfSeveralStoppedGivesNothingBackUntilTheLastOfThemIs() {
        var bench = DeskBench()
        let jobs = bench.ask("a fox", count: 2)
        _ = bench.desk.take(.removed(jobs[0]))
        let answer7 = bench.desk.giveBack(jobs[0])
        #expect(!answer7)
        _ = bench.desk.take(.removed(jobs[1]))
        let answer8 = bench.desk.giveBack(jobs[1])
        #expect(answer8)
    }

    @Test func aFailurePutAwayGivesNothingBack() {
        var bench = DeskBench()
        var job = bench.ask("a fox")[0]
        job.phase = .failed("out of memory")
        _ = bench.desk.take(.failed(job))
        _ = bench.desk.take(.removed(job))
        let answer9 = bench.desk.giveBack(job)
        #expect(!answer9)
    }

    @Test func anEmptyBriefOffersTheWordsOfWhatIsOnTheStage() {
        var bench = DeskBench()
        #expect(!bench.desk.canRecallStage(hasWords: true))
        let job = bench.ask("a fox")[0]
        #expect(!bench.desk.canRecallStage(hasWords: true), "the render offers its own")
        bench.land(job)
        #expect(bench.desk.canRecallStage(hasWords: true))
        #expect(!bench.desk.canRecallStage(hasWords: false))
        bench.fail(bench.ask("a heron")[0])
        #expect(bench.desk.canRecallStage(hasWords: false))
        _ = bench.desk.attach(Self.photo)
        #expect(!bench.desk.canRecallStage(hasWords: true), "it would swap out the picture just put there")
    }
}

@Suite struct ImageGenDeskTests {
    @Test func theFirstPressTakesTheStageAndTheNextWaitsOnTheShelf() {
        var bench = DeskBench()
        #expect(bench.desk.stage == .empty)
        let first = bench.ask("a fox")[0]
        #expect(bench.desk.watching == first.id)
        let second = bench.ask("a heron")[0]
        #expect(bench.desk.watching == first.id, "the one being watched is not swapped out")
        bench.land(first)
        #expect(bench.desk.exhibit?.id == first.expectedItem.id)
        #expect(bench.desk.unseen.isEmpty)
        let news = bench.land(second)
        #expect(news == .landed(DeskBench.picture(second), onStage: false, left: 0))
        #expect(
            bench.desk.exhibit?.id == first.expectedItem.id,
            "a picture somebody is looking at stays where it is")
        #expect(bench.desk.unseen == [second.expectedItem.id])
        bench.desk.show(.made(DeskBench.picture(second)))
        #expect(bench.desk.unseen.isEmpty && bench.desk.exhibit?.id == second.expectedItem.id)
    }

    @Test func aPressWhileNothingRunsMovesTheStageOffAnOldPicture() {
        var bench = DeskBench()
        let first = bench.ask("a fox")[0]
        bench.land(first)
        let second = bench.ask("a heron")[0]
        guard case .making(let job, let over?) = bench.desk.stage else {
            Issue.record("the stage follows the new render over the old picture")
            return
        }
        #expect(job.id == second.id && over.id == first.expectedItem.id)
        #expect(bench.desk.underNote == ImageGenStudioWords.previousShownNote)
        _ = bench.desk.take(.removed(second))
        #expect(
            bench.desk.stage == .showing(.made(DeskBench.picture(first))),
            "stopping it gives the old picture back")
    }

    @Test func anEditSaysThePictureUnderneathIsTheOneBeingChanged() {
        var bench = DeskBench()
        let first = bench.ask("a fox")[0]
        bench.land(first)
        let made = ImageGenExhibit.made(DeskBench.picture(first))
        #expect(bench.desk.start(from: made) == .replaced)
        _ = bench.ask("a fox in snow", references: bench.desk.slot.references)
        #expect(bench.desk.underNote == ImageGenStudioWords.editingShownNote)
    }

    @Test func aPhotoBeingChangedStandsInForWhateverWasThere() {
        var bench = DeskBench()
        let first = bench.ask("a fox")[0]
        bench.land(first)
        let photo = ImageGenReference(path: "/tmp/photo.jpg")
        let edit = bench.ask("add snow", references: [photo])[0]
        #expect(bench.desk.underlay == .changing(photo))
        #expect(bench.desk.underNote == ImageGenStudioWords.editingShownNote)
        bench.fail(edit)
        #expect(
            bench.desk.underlay == .previous(.made(DeskBench.picture(first))),
            "and one that failed gives back the picture whose verbs still work")
        #expect(bench.desk.underNote == nil)
    }

    @Test func aFailureKeepsThePictureAndWaitsForARetry() {
        var bench = DeskBench()
        let first = bench.ask("a fox")[0]
        bench.land(first)
        let second = bench.ask("a heron")[0]
        bench.fail(second)
        guard case .failed(let job, let over?) = bench.desk.stage else {
            Issue.record("a failure is said over the picture that was there")
            return
        }
        #expect(job.failure == "out of memory" && over.id == first.expectedItem.id)
        #expect(!bench.desk.isWaiting)
        let third = bench.ask("a heron again")[0]
        #expect(bench.desk.watching == third.id, "a new press leaves the failure behind")
        #expect(bench.desk.jobs.count == 2, "which stays on the shelf until it is put away")
    }

    @Test func variantsLandBesideTheFirstOfThem() {
        var bench = DeskBench()
        let four = bench.ask("a fox", count: 4)
        #expect(bench.desk.watching == four[0].id)
        #expect(bench.desk.slot.seed.last == 4)
        bench.land(four[0], left: 3)
        #expect(bench.desk.jobs.allSatisfy { $0.batch?.landed == 1 })
        for (index, job) in four.dropFirst().enumerated() { bench.land(job, left: 2 - index) }
        #expect(bench.desk.exhibit?.id == four[0].expectedItem.id)
        #expect(bench.desk.unseen.count == 3 && bench.desk.jobs.isEmpty)
        #expect(
            StudioShelf.merge(desk: bench.desk, machine: []).map(\.id)
                == four.reversed().map(\.expectedItem.id))
    }

    @Test func aStoppedOneHandsTheStageToTheNextWhenThereIsNothingElseToShow() {
        var bench = DeskBench()
        let four = bench.ask("a fox", count: 3)
        _ = bench.desk.take(.removed(four[0]))
        #expect(bench.desk.watching == four[1].id)
        #expect(bench.desk.stoppable?.id == four[1].id)
    }

    @Test func aClearedStageStaysClearUntilSomethingLands() {
        var bench = DeskBench()
        let first = bench.ask("a fox")[0]
        bench.desk.slot.promptDraft = "half a sentence"
        bench.desk.startOver()
        #expect(bench.desk.stage == .empty && bench.desk.slot.promptDraft.isEmpty)
        #expect(bench.desk.isWaiting, "the render goes on")
        _ = bench.desk.take(.moved(first))
        #expect(bench.desk.stage == .empty, "and a word about it does not take the stage back")
        bench.land(first)
        #expect(bench.desk.exhibit?.id == first.expectedItem.id)
    }

    @Test func rendersFromBeforeTheAppWasOpenedAreJoined() {
        var bench = DeskBench()
        var waiting = ImageGenJob(
            endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "b"), seed: 2,
            askedAt: Date(timeIntervalSince1970: 20))
        waiting.phase = .waiting(ahead: 1)
        var painting = ImageGenJob(
            endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "a"), seed: 1,
            askedAt: Date(timeIntervalSince1970: 10))
        painting.phase = .painting
        bench.desk.join([painting, waiting])
        #expect(bench.desk.watching == painting.id)
        #expect(bench.desk.jobs.map(\.id) == [painting.id, waiting.id])
    }

    @Test func progressIsNewsOnlyWhereItShows() {
        var bench = DeskBench()
        let first = bench.ask("a fox")[0]
        let second = bench.ask("a heron")[0]
        #expect(bench.desk.take(.progressed(first)) == .progressed)
        #expect(bench.desk.take(.progressed(second)) == .tile(second.id))
        let stranger = ImageGenJob(endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "x"), seed: 1)
        #expect(bench.desk.take(.progressed(stranger)) == .nothing)
        #expect(bench.desk.job(stranger.id) == nil)
    }

    @Test func againAsksForThatPictureWhateverTheChipsSay() {
        var bench = DeskBench()
        let held = ImageGenReference(path: "/tmp/photo.jpg")
        bench.desk.slot.aspect = .portrait
        let job = ImageGenJob(
            endpoint: DeskBench.arch,
            ask: ImageGenAsk(prompt: "a fox", aspect: .wide, size: .large, references: [held]),
            seed: 77)
        bench.desk.sent([job])
        bench.land(job)
        guard let exhibit = bench.desk.exhibit, let again = bench.desk.ask(behind: exhibit) else {
            Issue.record("a picture made here can be asked for again")
            return
        }
        #expect(again.aspect == .wide && again.size == .large && again.references == [held])
        bench.desk.recall(again)
        #expect(bench.desk.slot.aspect == .wide && bench.desk.slot.promptDraft == "a fox")
        #expect(bench.desk.slot.references == [held])
    }

    @Test func aKeptPictureIsAskedForWithWhatItsFileSays() {
        let bench = DeskBench()
        let kept = ImageGenExhibit.kept(ImageGenLibraryItem(filename: "ComfyUI_00003_.png"))
        #expect(bench.desk.ask(behind: kept) == nil, "nobody has read the file yet")
        var facts = ImageGenLibraryFacts(width: 1216, height: 832)
        facts.recipe = ComfyRecipe(
            prompt: "a lighthouse", seed: 5, engine: .fast, mode: .edit,
            references: ["photo.jpg"])
        let ask = bench.desk.ask(behind: kept, facts: facts)
        #expect(ask?.engine == .fast && ask?.aspect == .landscape)
        #expect(ask?.references.map(\.id) == ["photo.jpg [input]"])
        #expect(bench.desk.seed(of: kept, facts: facts) == 5)
    }

    @Test func editingAResultGoesOnFromItAndAnythingElseJoinsWhatIsHeld() {
        var bench = DeskBench()
        let photo = ImageGenReference(path: "/tmp/photo.jpg")
        bench.desk.slot.references = [photo]
        let job = bench.ask("a fox", references: [photo])[0]
        bench.land(job)
        let result = ImageGenExhibit.made(DeskBench.picture(job))
        #expect(bench.desk.start(from: result) == .replaced, "it was made from exactly this")
        #expect(bench.desk.isHeld(result))
        #expect(bench.desk.start(from: result) == .held)
        let other = ImageGenExhibit.kept(ImageGenLibraryItem(filename: "ComfyUI_00001_.png"))
        #expect(bench.desk.start(from: other) == .added(2))
        #expect(bench.desk.slot.references.count == 2)
        #expect(ImageGenDesk.Start.added(2).notice?.contains("<image2>") == true)
        for index in 3...ImageGenSlot.referenceLimit {
            let item = ImageGenLibraryItem(filename: "x\(index).png")
            #expect(bench.desk.start(from: .kept(item)) == .added(index))
        }
        #expect(bench.desk.start(from: .kept(ImageGenLibraryItem(filename: "y.png"))) == .full(ImageGenSlot.referenceLimit))
    }

    @Test func aPictureMadeHereIsKnownByItsFilesNameToo() {
        var bench = DeskBench()
        let photo = ImageGenReference(path: "/tmp/photo.jpg")
        bench.desk.slot.references = [photo]
        let job = bench.ask("a fox", references: [photo])[0]
        bench.land(job)
        let named = DeskBench.picture(job).exhibit
        #expect(named.isKept, "a notice names it as the machine's file")
        #expect(bench.desk.ask(behind: named)?.prompt == "a fox")
        #expect(bench.desk.seed(of: named) == job.seed)
        #expect(bench.desk.start(from: named) == .replaced, "it was made from exactly this")
        #expect(bench.desk.slot.references.first?.path.isEmpty == false, "with the copy held here")
    }

    @Test func aHeldNumberIsThePictureOnTheStagesOwn() {
        var bench = DeskBench()
        let two = bench.ask("a fox", count: 2)
        bench.land(two[0], left: 1)
        bench.land(two[1])
        #expect(bench.desk.slot.seed.last == 2)
        bench.desk.toggleSeed()
        #expect(bench.desk.slot.seed.held == 1, "the one being looked at, not the last one rolled")
        #expect(bench.desk.seeds(3) == [1, 2, 3])
        #expect(!ImageGenDesk.freshSeeds(2).contains(0))
        bench.desk.toggleSeed()
        #expect(bench.desk.slot.seed.held == nil)
        #expect(Set(bench.desk.seeds(4)).count == 4)
    }

    @Test func hidingTakesAPictureOffTheShelfAndCanBeUndone() {
        var bench = DeskBench()
        let first = bench.ask("a fox")[0]
        bench.land(first)
        let second = bench.ask("a heron")[0]
        bench.land(second)
        let heron = ImageGenExhibit.made(DeskBench.picture(second))
        let machine = [second.expectedItem, first.expectedItem]
        bench.desk.hide(heron)
        #expect(bench.desk.exhibit?.id == first.expectedItem.id, "the stage falls to the next one")
        #expect(
            StudioShelf.merge(desk: bench.desk, machine: machine).map(\.id)
                == [first.expectedItem.id])
        #expect(bench.desk.hiddenCount == 1 && bench.desk.isHidden(heron))
        bench.desk.showHidden(true)
        #expect(
            StudioShelf.merge(desk: bench.desk, machine: machine).map(\.id)
                == [second.expectedItem.id])
        bench.desk.unhide(heron)
        #expect(bench.desk.hiddenCount == 0 && !bench.desk.showsHidden)
        #expect(StudioShelf.merge(desk: bench.desk, machine: machine).count == 2)
    }

    @Test func hidingTurnsTheStageToWhatStoodBesideIt() {
        var bench = DeskBench()
        let jobs = ["a fox", "a heron", "an owl"].map { bench.ask($0)[0] }
        jobs.forEach { bench.land($0) }
        let machine = jobs.reversed().map(\.expectedItem)
        func beside(_ job: ImageGenJob) -> ImageGenExhibit? {
            StudioShelf.neighbour(
                of: job.expectedItem.id, in: StudioShelf.merge(desk: bench.desk, machine: machine))
        }
        let heron = ImageGenExhibit.made(DeskBench.picture(jobs[1]))
        bench.desk.show(heron)
        bench.desk.hide(heron, revealing: beside(jobs[1]))
        #expect(bench.desk.exhibit?.id == jobs[0].expectedItem.id, "the older one is next")
        let fox = ImageGenExhibit.made(DeskBench.picture(jobs[0]))
        bench.desk.hide(fox, revealing: beside(jobs[0]))
        #expect(bench.desk.exhibit?.id == jobs[2].expectedItem.id, "and the last falls back")
        bench.desk.unhide(heron)
        bench.desk.show(heron)
        bench.desk.hide(.made(DeskBench.picture(jobs[2])), revealing: heron)
        #expect(bench.desk.exhibit?.id == heron.id, "hiding another tile leaves the stage alone")
    }

    @Test func hidingUnderARenderGoesOnWatchingIt() {
        var bench = DeskBench()
        let first = bench.ask("a fox")[0]
        bench.land(first)
        let second = bench.ask("a heron")[0]
        bench.desk.hide(
            .made(DeskBench.picture(first)),
            revealing: .kept(ImageGenLibraryItem(filename: "older.png")))
        #expect(bench.desk.watched?.id == second.id)
    }

    @Test func theHiddenListIsEachMachinesOwnAndBounded() {
        var hidden = ImageGenHidden()
        for index in 0..<(ImageGenHidden.limit + 3) { hidden.hide("\(index)", on: DeskBench.arch) }
        #expect(hidden.count(on: DeskBench.arch) == ImageGenHidden.limit)
        #expect(!hidden.holds("0", on: DeskBench.arch) && hidden.holds("5", on: DeskBench.arch))
        #expect(!hidden.holds("5", on: ImageGenEndpoint(host: "other")))
    }

    @Test func movingToAnotherMachineTakesTheBriefAndLeavesWhatItCannotOpen() {
        var bench = DeskBench()
        bench.desk.slot.promptDraft = "a fox"
        bench.desk.slot.engine = .fast
        bench.desk.slot.references = [
            ImageGenReference(path: "/tmp/photo.jpg"),
            ImageGenReference(path: "", kept: ImageGenLibraryItem(filename: "a.png")),
            ImageGenReference(path: "/tmp/b.png", kept: ImageGenLibraryItem(filename: "b.png")),
        ]
        let job = bench.ask("a heron")[0]
        bench.desk.move(to: ImageGenEndpoint(host: "studio"))
        #expect(bench.desk.slot.promptDraft == "a fox" && bench.desk.slot.engine == .fast)
        #expect(bench.desk.slot.references.map(\.path) == ["/tmp/photo.jpg", "/tmp/b.png"])
        #expect(bench.desk.slot.references.allSatisfy { $0.kept == nil })
        #expect(bench.desk.job(job.id) != nil, "what is out goes on being followed")
    }

    @Test func aBriefIsPickedUpWhereItWasLeft() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ledger = ImageGenLedger(folder: folder)
        let photo = folder.appendingPathComponent("photo.png")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: photo)

        var left = DeskBench().desk
        left.keepDraft(in: ledger)
        #expect((ledger.read(.draft) as ImageGenDraft?) == nil, "an empty brief is not kept")
        left.slot.promptDraft = "half a sentence"
        left.slot.negative = "text"
        left.slot.seed.held = 9
        left.slot.references = [
            ImageGenReference(path: photo.path), ImageGenReference(path: "/tmp/gone.png"),
            ImageGenReference(path: "", kept: ImageGenLibraryItem(filename: "a.png")),
        ]
        left.keepDraft(in: ledger)
        left.hide(.kept(ImageGenLibraryItem(filename: "b.png")))
        left.keepHidden(in: ledger)

        var back = DeskBench().desk
        back.restore(from: ledger)
        #expect(back.slot.promptDraft == "half a sentence" && back.slot.negative == "text")
        #expect(back.slot.seed.held == 9 && back.hiddenCount == 1)
        #expect(
            back.slot.references.map(\.id) == [photo.path, "a.png"],
            "a photo that is gone is not held, and the machine's own picture is")

        var stale = DeskBench().desk
        stale.restore(left.draft(at: Date(timeIntervalSinceNow: -15 * 86_400)))
        #expect(stale.slot.promptDraft.isEmpty, "a brief two weeks old was abandoned")

        var elsewhere = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(host: "studio")))
        elsewhere.restore(left.draft())
        #expect(elsewhere.slot.references.map(\.path) == [photo.path])
    }

    @Test func theCountOutsideTheStudioIsAboutThePictureBeingPainted() {
        let now = Date(timeIntervalSince1970: 2_000)
        #expect(ImageGenOverview([]).isIdle)
        var painting = ImageGenJob(
            endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "a"), seed: 1, expected: 40)
        painting.phase = .painting
        painting.startedAt = now.addingTimeInterval(-10)
        let waiting = ImageGenJob(
            endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "b"), seed: 2, expected: 20)
        var failed = waiting
        failed.phase = .failed("no")
        let overview = ImageGenOverview([waiting, painting, failed])
        #expect(overview.out == 2 && overview.current?.id == painting.id)
        #expect(overview.fraction(now: now) == 0.25)
        #expect(overview.due == now.addingTimeInterval(50), "the last of them, not the one in hand")
        #expect(ImageGenOverview([painting]).due == now.addingTimeInterval(30))
        #expect(ImageGenOverview([waiting]).due == nil, "a machine that has not begun promises nothing")
        let untimed = ImageGenJob(endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "c"), seed: 3)
        #expect(ImageGenOverview([painting, untimed]).due == nil)
        #expect(overview.fraction(now: now.addingTimeInterval(500)) == 0.95)
        painting.progress = ImageGenProgress(stage: .painting, step: 5, steps: 10)
        #expect(ImageGenOverview([painting]).fraction(now: now) == 0.5)
        painting.expected = nil
        painting.progress = nil
        #expect(ImageGenOverview([painting]).fraction(now: now) == nil, "nothing measured, no bar")
    }

    @Test func theMarkOutsideTheWindowCountsOnlyWhatIsWorthCounting() {
        let now = Date(timeIntervalSince1970: 2_000)
        var painting = ImageGenJob(
            endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "a"), seed: 1, expected: 40)
        painting.phase = .painting
        painting.startedAt = now.addingTimeInterval(-10)
        let waiting = ImageGenJob(endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "b"), seed: 2)
        #expect(StudioMark(pictures: ImageGenOverview([])) == .quiet)
        #expect(StudioMark(pictures: ImageGenOverview([]), clip: .landed) == .quiet)

        let one = StudioMark(pictures: ImageGenOverview([painting]), now: now)
        #expect(one.progress == 0.25 && one.count == 0, "a badge that says 1 says nothing")
        let queued = StudioMark(pictures: ImageGenOverview([waiting]), now: now)
        #expect(queued.progress == 0, "asked for and not begun is an empty bar, not a missing one")
        let two = StudioMark(
            pictures: ImageGenOverview([painting, waiting]), clip: .rendering(0.8), now: now)
        #expect(two.progress == 0.25 && two.count == 3, "the picture speaks before the clip")
        let clip = StudioMark(pictures: ImageGenOverview([]), clip: .rendering(0.8149), now: now)
        #expect(clip.progress == 0.81 && clip.count == 0)
        #expect(StudioMark(pictures: ImageGenOverview([]), clip: .saving).progress == 1)
    }

    @Test func theLightOnTheWayInSaysWhereThePictureIs() {
        let now = Date(timeIntervalSince1970: 2_000)
        var job = ImageGenJob(
            endpoint: DeskBench.arch, ask: ImageGenAsk(prompt: "a"), seed: 1, expected: 40)
        func light() -> ForgeLight { ImageGenOverview([job]).light(landed: true, now: now) }
        #expect(light() == .waking)
        job.phase = .waiting(ahead: 2)
        #expect(light() == .waiting(ahead: 2))
        job.phase = .painting
        #expect(light() == .waking, "begun and still loading")
        job.startedAt = now.addingTimeInterval(-20)
        #expect(light() == .rendering(0.5))
        job.progress = ImageGenProgress(stage: .painting, step: 5, steps: 20)
        #expect(light() == .rendering(0.25), "the machine's own count comes before the clock")
        job.progress = ImageGenProgress(stage: .decoding)
        #expect(light() == .saving, "a bar that was full never empties before the picture is here")
        job.phase = .collecting
        #expect(light() == .saving)
        job.phase = .failed("no")
        #expect(light() == .landed, "what is over is said by whether it was seen")
        #expect(ImageGenOverview([]).light(landed: true, failed: true) == .failed)
        #expect(ImageGenOverview([]).light() == .dark)
        #expect(ImageGenEntryPoint.spoken(.dark, out: 0) == nil)
    }

    @Test func aPictureFromBeforeTheAppWasStartedIsShownFromItsNotice() {
        var bench = DeskBench()
        let earlier = DeskBench.picture(bench.ask("a fox")[0])
        var fresh = DeskBench()
        fresh.land(fresh.ask("a heron")[0])
        let count = fresh.desk.slot.pictures.count
        fresh.desk.show(remembered: earlier)
        #expect(fresh.desk.exhibit?.id == ImageGenExhibit.made(earlier).id)
        fresh.desk.show(remembered: earlier)
        #expect(fresh.desk.slot.pictures.count == count + 1, "it takes one place, however often it is opened")
    }

    @Test func onePressIsOneNoticeThatEndsWithASound() throws {
        var bench = DeskBench()
        let three = bench.ask("a fox in snow\nsoft light", count: 3)
        var second = three[1]
        second.batch?.landed = 1
        var third = three[2]
        third.batch?.landed = 2
        let notices = [(three[0], 2), (second, 1), (third, 0)].map {
            ImageGenArrival(
                ImageGenLanding(
                    job: $0.0, picture: DeskBench.picture($0.0), data: Data(), left: $0.1))
        }
        #expect(Set(notices.map(\.id)).count == 1)
        #expect(notices.map(\.isLast) == [false, false, true])
        #expect(notices[0].title == "a fox in snow")
        #expect(notices[0].body == "1 of 3 are here" && notices[2].body == "All 3 are here")
        let offers = notices.flatMap(\.answers)
        #expect(offers.isEmpty, "a notice about several does not say which one a button means")
        var broken = three[1]
        broken.phase = .failed("no room")
        let failure = try #require(ImageGenArrival(failed: broken))
        #expect(failure.id == notices[0].id && failure.body == "no room")
        #expect(failure.failedJob == broken.id, "another of the press moving on says nothing about it")
        #expect(notices.compactMap(\.failedJob).isEmpty)
        let after = ImageGenArrival(
            ImageGenLanding(
                job: second, picture: DeskBench.picture(second), data: Data(), left: 0, failed: broken.id))
        #expect(after.body == "2 of 3 are here" && after.picture != nil)
        #expect(after.failedJob == broken.id && after.answers == [.retry], "the one that failed can still be tried again")

        let alone = bench.ask("a heron")[0]
        let notice = ImageGenArrival(
            ImageGenLanding(job: alone, picture: DeskBench.picture(alone), data: Data(), left: 0))
        #expect(notice.body == "Painted in 12s on arch")
        #expect(notice.answers == [.save, .again, .edit] && notice.owner == alone.owner)
        #expect(notice.answers.filter(\.opensApp) == [.edit])
        let verbs: [ImageGenAction] = [.save, .again, .reference]
        #expect(notice.answers.map(\.title) == verbs.map(\.phoneTitle))
        #expect(notice.answers.map(\.symbol) == verbs.map(\.symbol))
        #expect(StudioNoticeKind.failed.answers.map(\.title) == [ImageGenJobWords.tryAgain])
        let carried = try #require(ImageGenArrival(carried: notice.carried))
        #expect(carried == notice)
        #expect(carried.picture?.ask == alone.ask)
        #expect(ImageGenArrival(carried: ["sessionID": "a chat"]) == nil)
        #expect(ImageGenArrival(failed: alone) == nil)
    }

    @Test func thePictureOffersWhatItCanDo() {
        #expect(
            ImageGenAction.offered(hasWords: false, sharing: true, tapOpens: true)
                == [.save, .share, .copy, .reference, .hide])
        #expect(
            ImageGenAction.offered(hasWords: true, hidden: true, sharing: false, tapOpens: false)
                == [.save, .copy, .open, .again, .several, .reference, .recall, .unhide])
        #expect(
            ImageGenAction.buttons(hasWords: true, sharing: true, tapOpens: false)
                == [.save, .share, .copy, .open, .again, .reference])
        #expect(ImageGenAction.allCases.filter(\.isDestructive) == [.discard])
    }

    @Test func aPictureFromAnywhereJoinsWhatIsHeld() {
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: DeskBench.arch))
        let first = desk.attach(ImageGenReference(path: "/tmp/a.png"))
        #expect(first == .replaced && first.notice == nil, "the first is plain to see in the brief")
        #expect(desk.attach(ImageGenReference(path: "/tmp/b.png")) == .added(2))
        #expect(desk.attach(ImageGenReference(path: "/tmp/a.png")) == .held)
        #expect(desk.slot.references.map(\.path) == ["/tmp/a.png", "/tmp/b.png"])
        for number in 3...ImageGenSlot.referenceLimit {
            #expect(desk.attach(ImageGenReference(path: "/tmp/\(number).png")) == .added(number))
        }
        let more = desk.attach(ImageGenReference(path: "/tmp/one too many.png"))
        #expect(more == .full(ImageGenSlot.referenceLimit) && more.notice != nil)
        #expect(desk.attach(ImageGenReference(path: "/tmp/b.png")) == .held, "which is the truer thing to say")
        #expect(desk.slot.references.count == ImageGenSlot.referenceLimit)
    }

    @Test func everyStagedStateIsOneTheDeskCanBeIn() {
        func stage(_ state: ImageGenDemo.State) -> (ImageGenDemo.Scene, ImageGenStage) {
            let scene = ImageGenDemo.scene(state) { "/tmp/drawing \($0).png" }
            return (scene, scene.desk.stage)
        }
        for state in [ImageGenDemo.State.empty, .drafting, .refused, .hidden, .rewrite] {
            #expect(stage(state).1 == .empty, "\(state)")
        }
        #expect(stage(.drafting).0.desk.slot.references.count == 1)
        #expect(stage(.refused).0.desk.refusal != nil && stage(.refused).0.refused != nil)
        #expect(stage(.hidden).0.desk.hiddenCount == 2 && stage(.hidden).0.desk.showsHidden)
        #expect(stage(.rewrite).0.rewrite?.phase == .landed)
        guard case .making(let painting, _) = stage(.painting).1 else {
            Issue.record("painting shows no render")
            return
        }
        #expect(painting.isPainting && stage(.painting).0.sketches.count == 1)
        guard case .showing = stage(.done).1, case .failed(let failed, let over) = stage(.failed).1 else {
            Issue.record("a landing or a failure is not on the stage")
            return
        }
        #expect(failed.failure != nil && over != nil, "a failure leaves the picture before it in view")
        guard case .making(let cloudy, _) = stage(.cloudPainting).1, case .showing(let landed) = stage(.cloudDone).1 else {
            Issue.record("the cloud's picture is not on the stage")
            return
        }
        #expect(cloudy.endpoint.isCloud && landed.cloud?.counted == 2)
        for state in [ImageGenDemo.State.cloudRefused, .cloudClosed, .cloudFull, .cloudShort, .away] {
            guard case .failed(let job, _) = stage(state).1 else {
                Issue.record("\(state) is no failure")
                continue
            }
            #expect((job.refusal != nil) == (state != .away))
        }
        #expect(stage(.cloudWaiting).0.desk.jobs.first?.isPostponed() == true)
        let several = stage(.several).0
        #expect(several.desk.out.count == 2 && several.made.count == 2)
    }

    @Test func bothDesksShelvesPassTheirOwnChecks() {
        #expect(StudioShelfCheck.run() == [])
        #expect(StudioLayoutCheck.run() == [])
        #expect(ImageGenDoorCheck.run() == [])
    }
}
