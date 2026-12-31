import Foundation
import Testing

@testable import TailscodeCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func standing(
    balance: Int = 5, bought: Int = 0, plan: CloudStanding.Plan? = nil, free: Int = 5, consent: Int = CloudConsent.version,
    closed: CloudStanding.Closing? = nil, fullUntil: Date? = nil, open: Bool = true
) -> CloudStanding {
    CloudStanding(
        open: open, balance: balance, bought: bought, plan: plan, free: free, consent: consent, closed: closed, fullUntil: fullUntil)
}

@Suite("Who may paint in the cloud")
struct CloudGateTests {
    @Test("What stands in the way is told in the order that helps, and nothing is asked before it is needed")
    func order() {
        let closing = CloudStanding.Closing(reason: "sexual", until: now.addingTimeInterval(3_600))
        #expect(CloudGate.answer(for: 1, standing: standing(), now: now) == .paint)
        #expect(CloudGate.answer(for: 1, standing: standing(consent: 0), now: now) == .ask)
        #expect(CloudGate.answer(for: 2, standing: standing(balance: 1), now: now) == .short(needs: 2, left: 1))
        #expect(CloudGate.answer(for: 9, standing: standing(balance: 0, consent: 0), now: now) == .short(needs: 9, left: 0),
            "saying yes to what leaves the network always paints, so what is missing is said before it")
        #expect(
            CloudGate.answer(for: 1, standing: standing(consent: 0, closed: closing), now: now)
                == .refuse(CloudRefusal(.closed, reason: "sexual", until: closing.until)))
        #expect(
            CloudGate.answer(for: 1, standing: standing(closed: closing), now: now.addingTimeInterval(7_200)) == .paint,
            "a closing ends by itself")
        #expect(
            CloudGate.answer(for: 1, standing: standing(fullUntil: now.addingTimeInterval(60)), now: now)
                == .refuse(CloudRefusal(.full, until: now.addingTimeInterval(60))))
        #expect(CloudGate.answer(for: 1, standing: standing(open: false), now: now) == .refuse(CloudRefusal(.away)))
    }

    @Test("A question this version has no words for is never answered for the person")
    func beyond() {
        let newer = CloudStanding(balance: 5, consent: 1, consentAsked: CloudConsent.version + 1)
        #expect(CloudGate.answer(for: 1, standing: newer, now: now) == .refuse(CloudRefusal(.outdated)))
    }

    @Test("Free ones are only called free for somebody who has nothing else")
    func free() {
        #expect(standing(balance: 4).freeLeft == 4)
        #expect(standing(balance: 14, bought: 10).freeLeft == nil)
        #expect(standing(balance: 5, plan: .init(left: 20, cap: 60, monthly: 20)).freeLeft == nil)
        #expect(standing(balance: 50).freeLeft == nil, "what one payment brings is not the five to start with")
        #expect(standing(balance: 3, plan: .init(left: 20, cap: 60, monthly: 20)).left == 23)
    }

    @Test("Somebody new has one picture, in Max, and it is what every page says they have")
    func newcomer() {
        let new = CloudDemo.newcomer
        #expect(new.left == 0 && new.freeLeft == nil && new.hasOnlyFreeMax)
        #expect(CloudWords.left(new) == "1 free in Max" && CloudWords.modelLine(new).hasSuffix("1 free in Max"))
        #expect(CloudWords.balance(new).words == "1 free picture" && CloudWords.balance(new).number == "1")
        #expect(CloudWords.rows(new).map(\.title) == ["Painted in Max"])
        #expect(CloudGate.answer(for: new.takes(.max, each: 5), standing: new, now: now) == .ask)
        #expect(CloudGate.answer(for: new.takes(.oneK, each: 1), standing: new, now: now) == .short(needs: 1, left: 0))
        #expect(CloudGate.answer(for: new.takes(.max, each: 5, count: 2), standing: new, now: now) == .short(needs: 5, left: 0))
        let after = new.withoutFreeMax
        #expect(CloudWords.left(after) == "0 left" && CloudWords.balance(after).words == "0 cloud pictures left")
        #expect(CloudWords.rows(after).isEmpty && CloudWords.thisOneDetail(0, left: 0).hasPrefix("Free"))
    }

    @Test("A pack says what it is where every one of it is painted in Max")
    func packs() {
        #expect(CloudPlans.Pack.allCases.map { CloudWords.each("$0.30", of: $0) } == [
            "$0.30 each, or 2 in Max", "$0.30 each, or 8 in Max", "$0.30 each, or 24 in Max",
        ])
    }

    @Test("The first picture in Max takes nothing, and only that one")
    func max() {
        let new = CloudStanding(balance: 5, free: 5, maxFree: true)
        #expect(new.takes(.max, each: 5) == 0 && new.takes(.max, each: 5, count: 4) == 15)
        #expect(new.takes(.fourK, each: 4) == 4, "the free one is no other size's")
        #expect(new.withoutFreeMax.takes(.max, each: 5) == 5 && new.withoutFreeMax.left == 5)
        #expect(CloudGate.answer(for: 0, standing: CloudStanding(balance: 0, maxFree: true, consent: 1), now: now) == .paint)
        #expect(CloudWords.uses(0, of: 4) == CloudWords.uses(0) && CloudWords.uses(5, of: 4) == "4 left")
        #expect(CloudWords.rows(new).map(\.title) == ["5 free to start with", "1 in Max, free"])
        #expect(CloudWords.again(inMax: 0) == CloudWords.tryMax && CloudWords.again(inMax: 5).contains("5"))
    }

    @Test("A bought pack adds to the balance as bought ones, never as gifts")
    func bought() {
        let after = CloudStanding(balance: 44).added(10)
        #expect(after.left == 54 && after.bought == 10 && after.given == 44)
    }

    @Test("The balance page names every source in the order it is spent, and says when more comes")
    func rows() {
        let day = now.addingTimeInterval(86_400 * 3)
        let rows = CloudWords.rows(
            standing(balance: 11, bought: 8, plan: .init(left: 50, cap: 60, monthly: 20, nextAt: day)))
        #expect(rows.map(\.source) == [.plan, .given, .bought])
        #expect(rows[0].title == "50 from Pro, of up to 60")
        #expect(rows[0].detail.hasPrefix("10 more"), "what does not fit under the cap is not promised")
        #expect(rows[1].title == "3 free to start with" && rows[2].title == "8 bought")
        #expect(CloudWords.rows(standing(balance: 0, plan: .init(left: 60, cap: 60, monthly: 20, nextAt: day)))[0].detail == "full")
        #expect(CloudWords.rows(standing(balance: 0)).isEmpty)
    }
}

@Suite("The brief of a cloud picture")
struct CloudSlotTests {
    private let model = CloudBench.catalog.model!

    @Test("Cloud has its own sizes and shapes, and leaves nothing on that it would not read")
    func choices() {
        var slot = ImageGenSlot(endpoint: ImageGenEndpoint(host: "studio-pc"), engine: .quality)
        slot.setCloud(.twoK, model: model)
        #expect(slot.paintsInCloud && slot.value(of: .engine) == CloudWords.name && slot.value(of: .size) == "2K")
        #expect(!slot.applies(.detail) && !slot.negativeApplies && !slot.seedApplies)
        #expect(slot.referenceLimit == model.references)
        slot.advance(.size)
        #expect(slot.cloud == .fourK)
        slot.advance(.size)
        #expect(slot.cloud == .max && slot.value(of: .size) == "Max")
        slot.advance(.engine)
        #expect(!slot.paintsInCloud && slot.engine == .quality, "walking the engines leaves the cloud where it was entered from")
        for _ in ImageGenEngine.allCases { slot.advance(.engine) }
        #expect(!slot.paintsInCloud, "and never walks into it")
    }

    @Test("With no catalog the choice is there and does nothing")
    func dark() {
        var slot = ImageGenSlot(endpoint: ImageGenEndpoint(host: "studio-pc"))
        slot.cloud = .oneK
        #expect(!slot.paintsInCloud && slot.value(of: .engine) == slot.engine.short)
    }

    @Test("What is asked with Cloud chosen says so, and what a picture was made with is asked the same way again")
    func ask() throws {
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(host: "studio-pc")))
        desk.slot.setCloud(.oneK, model: model)
        #expect(desk.ask("a red door").cloud == .oneK)
        desk.slot.setEngine(.turbo)
        #expect(desk.ask("a red door").cloud == nil)
        let made = CloudBench.picture(named: "a", at: now)
        desk.show(remembered: made)
        #expect(desk.ask(behind: .made(made), facts: nil)?.cloud == .oneK)
    }
}

@Suite("Where cloud pictures are kept")
struct CloudShelfTests {
    @Test("They stand among the machine's by when each was asked for")
    func order() {
        let desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(host: "studio-pc")))
        func machine(_ moment: TimeInterval) -> ImageGenLibraryItem {
            let job = ImageGenJob(
                endpoint: desk.slot.endpoint, ask: ImageGenAsk(prompt: "a"), seed: 1, askedAt: now.addingTimeInterval(moment))
            return job.expectedItem
        }
        let listed = [machine(300), machine(100)]
        let clouds = [CloudBench.picture(named: "a", at: now.addingTimeInterval(200)), CloudBench.picture(named: "b", at: now.addingTimeInterval(400))]
        let shelf = StudioShelf.merge(desk: desk, machine: listed, cloud: clouds)
        #expect(shelf.map(\.id) == [clouds[1], clouds[0]].map { ImageGenExhibit.made($0).id }.enumerated().flatMap { [$1, listed[$0].id] })
    }

    @Test("A computer's pictures whose names carry no day come after them")
    func beforeUndated() {
        let desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(host: "studio-pc")))
        let undated = ["ComfyUI_00012_.png", "ComfyUI_00011_.png"].map { ImageGenLibraryItem(filename: $0) }
        let cloud = CloudBench.picture(named: "a", at: now)
        let shelf = StudioShelf.merge(desk: desk, machine: undated, cloud: [cloud])
        #expect(shelf.map(\.id) == [ImageGenExhibit.made(cloud).id] + undated.map(\.id))
    }

    @Test("A picture whose line was lost is still a picture, and deleting one takes the file and the line")
    func lostPage() throws {
        let bench = CloudBench(PretendCloud())
        defer { bench.clear() }
        let path = try #require(bench.shelf.write(PretendCloud.jpeg(width: 4, height: 3), prefix: "lost"))
        let found = try #require(bench.shelf.pictures.first)
        #expect(found.path == path && found.cloud?.tile == CloudShelf.tile("lost"))
        #expect(!ImageGenFacts.line(for: found).isEmpty)
        bench.shelf.delete(found)
        #expect(bench.shelf.pictures.isEmpty && !FileManager.default.fileExists(atPath: path))
    }
}

@Suite("The cloud on the first-picture page")
struct CloudFirstPictureTests {
    private let five = CloudTeaser(free: 5, left: 5)

    private func read(_ name: String, _ cloud: CloudTeaser?, wantsComputer: Bool = false, hasAsked: Bool = false) throws -> FirstPicture {
        try #require(FirstPicture.staged(name))
            .read(by: .init(cloud: cloud, wantsComputer: wantsComputer, hasAsked: hasAsked))
    }

    @Test("It leads where the computer never will paint, and says why in one line")
    func leads() throws {
        let page = try read("impossible", five)
        #expect(page.button?.act == .cloud && page.aside?.act == .computer && page.second == nil)
        #expect(page.facts.map(\.words).first == "5 pictures free, nothing to install")
        #expect(page.facts.last?.words.contains("macbook") == true)
        #expect(try read("nobody", five).button?.act == .cloud, "and for somebody who has no computer at all")
        let back = try read("impossible", five, wantsComputer: true)
        #expect(back.button?.act == .lookAgain && back.second?.act == .cloud && back.aside == nil)
    }

    @Test("A computer that can keeps the first button, and so does one something can be done about")
    func behind() throws {
        for name in ["offer", "trouble", "driver", "update", "room"] {
            let plain = try read(name, nil)
            let page = try read(name, five)
            #expect(page.button == plain.button && page.title == plain.title, "\(name)")
            #expect(page.second?.act == .cloud && page.secondNote == "5 free, painted by Google or OpenAI", "\(name)")
        }
    }

    @Test("Where the free one is in Max the page says so, and promises nothing to somebody who has others")
    func best() throws {
        let newcomer = try #require(CloudTeaser(CloudBench.catalog, CloudDemo.newcomer))
        let page = try read("impossible", newcomer)
        #expect(page.facts.first == .init(symbol: "gift", words: "1 free in the best quality, nothing to install"))
        #expect(try read("offer", newcomer).secondNote == "1 free in the best quality, by Google or OpenAI")
        var subscriber = CloudDemo.standing
        subscriber.maxFree = true
        #expect(CloudTeaser(CloudBench.catalog, subscriber)?.line == "34 left, painted by Google or OpenAI")
        let spent = try #require(CloudTeaser(CloudBench.catalog, CloudDemo.newcomer.withoutFreeMax))
        #expect(!spent.isGift && spent.line == "Painted by Google or OpenAI")
    }

    @Test("While a computer is set up it is there once something is asked for")
    func meanwhile() throws {
        #expect(try read("working", five).second == nil)
        #expect(try read("working", five, hasAsked: true).second?.act == .cloud)
        #expect(try read("ready", five, hasAsked: true).second == nil)
    }

    @Test("With no catalog, or a closed door, the page is the one it always was")
    func dark() throws {
        for name in ["looking", "offer", "impossible", "nobody", "trouble", "working"] {
            let page = try read(name, nil, hasAsked: true)
            #expect(page.second == nil && page.aside == nil && page.button?.act != .cloud, "\(name)")
        }
        #expect(CloudTeaser(.none, standing()) == nil)
        #expect(CloudTeaser(CloudBench.catalog, standing(closed: .init(reason: "many", until: nil))) == nil)
        #expect(CloudTeaser(CloudBench.catalog, nil)?.free == nil, "no number is promised before the server has said it")
    }
}

@Suite("What a refused cloud picture says")
struct CloudRefusalWordsTests {
    @Test("Every reason has a title, a sentence and a way on, and none is told as somebody's fault without one")
    func whole() {
        for kind in CloudRefusal.Kind.allCases {
            let refusal = CloudRefusal(kind, until: now.addingTimeInterval(3_600))
            #expect(!refusal.title.isEmpty && !refusal.sentence(left: 3, now: now).isEmpty, "\(kind)")
            #expect(!refusal.sentence(left: 3, now: now).contains("%"), "\(kind)")
            #expect(!refusal.acts(hasMachine: true, now: now).isEmpty, "\(kind)")
        }
    }

    @Test("A computer of one's own is offered wherever it could paint it, and never for words nobody should")
    func instead() {
        #expect(CloudRefusal(.full, until: now.addingTimeInterval(60)).acts(hasMachine: true, now: now) == [.whenOpens, .onMachine])
        #expect(CloudRefusal(.closed).acts(hasMachine: false, now: now) == [.look])
        #expect(!CloudRefusal(.words, reason: "child").acts(hasMachine: true, now: now).contains(.onMachine))
    }

    @Test("A reason a newer server names is read as one without a name")
    func newer() throws {
        let refusal = try JSONDecoder().decode(CloudRefusal.self, from: Data(#"{"kind":"weather"}"#.utf8))
        #expect(refusal.kind == .other)
    }
}

@Suite("What Pro says of cloud pictures")
struct CloudPlansTests {
    @Test("Nothing at all until the cloud paints for this copy")
    func conditional() {
        #expect(!ProOffer.perks(cloudPictures: false).contains { $0.symbol == CloudWords.symbol })
        #expect(ProOffer.perks(cloudPictures: true).filter { $0.symbol == CloudWords.symbol }.count == 1)
        #expect(ProOffer.perks(cloudPictures: true).last?.symbol == DelegateEntryPoint.symbol)
        #expect(ProPlans.onceCaption(cloudPictures: false) == nil)
    }

    @Test("Every pack is priced by its own number")
    func packs() {
        for pack in CloudPlans.Pack.allCases { #expect(pack.rawValue.hasSuffix(".\(pack.pictures)")) }
    }
}
