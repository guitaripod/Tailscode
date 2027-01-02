import Foundation
import Testing

@testable import TailscodeCore

/// The one list of who can paint, and what choosing from it changes.
@Suite("Who paints")
struct PaintMenuTests {
    private static let arch = ImageGenEndpoint(host: "arch")
    private static let kleinFile = ImageGenModelFile.kleinDiffusion.path

    private func slot(_ change: (inout ImageGenSlot) -> Void = { _ in }) -> ImageGenSlot {
        var slot = ImageGenSlot(endpoint: Self.arch)
        change(&slot)
        return slot
    }

    private func hand(
        _ slot: ImageGenSlot? = nil, machine: Bool = true, seen: ImageGenSighting? = nil, device: DeviceStanding? = .ready,
        cloud: Bool = true, clock: ImageGenClock = ImageGenClock()
    ) -> PaintHand {
        PaintHand(
            slot: slot ?? self.slot(), machine: machine ? .init(name: "arch", sighting: seen) : nil, device: device,
            cloud: cloud ? .init(standing: nil) : nil, clock: clock)
    }

    private func seen(_ reachable: Bool, missing: [String] = []) -> ImageGenSighting {
        ImageGenSighting(host: Self.arch.displayHost, reachable: reachable, missingModels: missing)
    }

    @Test("The computer comes first, the device next, and what leaves the network last, under a heading that says so")
    func order() {
        let menu = PaintMenu(hand())
        #expect(menu.sections[0].title == CloudWords.onMachine("arch"))
        #expect(menu.sections[1].title?.hasPrefix(PaintWords.offline) == true)
        #expect(menu.sections[2].title == CloudWords.leaves && menu.sections.map(\.isPages) == [false, false, false, true])
        #expect(menu.sections.map { $0.rows.map(\.act) } == [
            ImageGenEngine.allCases.map(PaintMenu.Act.engine), [.device], [.cloud], [.computer, .deviceSetup, .balance],
        ])
    }

    @Test("Only what is there is listed, and somebody with no computer is shown the way to one")
    func onlyWhatIsThere() {
        let acts = { (hand: PaintHand) in PaintMenu(hand).sections.flatMap(\.rows).map(\.act) }
        #expect(acts(hand(machine: false, cloud: false)) == [.device, .findComputer, .deviceSetup])
        #expect(acts(hand(machine: false, device: nil)) == [.cloud, .findComputer, .balance])
        #expect(acts(hand(device: nil, cloud: false)) == ImageGenEngine.allCases.map(PaintMenu.Act.engine) + [.computer])
    }

    @Test("A device that could paint offers its setup, says how far that is, and paints only once it is done")
    func deviceOnItsWay() throws {
        let row = { (standing: DeviceStanding) throws -> PaintMenu.Row in
            let hand = hand(machine: false, device: standing, cloud: false)
            #expect(!hand.hasDevice && hand.ready.isEmpty && hand.home(for: nil) == nil)
            return try #require(PaintMenu(hand).sections.first?.rows.first)
        }
        let absent = try row(.absent)
        #expect(absent.act == .deviceSetup && absent.title == DeviceSetupWords.row && !absent.isDimmed)
        let arriving = try row(.arriving(0.42))
        #expect(arriving.act == .deviceSetup && arriving.detail?.contains("42") == true)
        let stopped = try row(.stopped)
        #expect(stopped.act == .deviceSetup && stopped.isLacking)
    }

    @Test("A device that never will is listed dimmed with the reason, and has no page to open")
    func deviceThatCannot() {
        for lack in [DeviceLack.memory, .chip, .system("iOS 27")] {
            let rows = PaintMenu(hand(device: .unable(lack))).sections.flatMap(\.rows)
            let dimmed = rows.filter(\.isDimmed)
            #expect(dimmed.map(\.act) == [.device] && dimmed[0].detail == lack.sentence && !dimmed[0].isOn)
            #expect(!rows.contains { $0.act == .deviceSetup })
        }
    }

    @Test("Exactly one row is on, and it is the one that paints", arguments: PaintSource.allCases)
    func oneIsOn(_ source: PaintSource) {
        let slot = slot {
            switch source {
            case .machine: $0.setEngine(.turbo)
            case .device: $0.setDevice()
            case .cloud: $0.setCloud(.oneK, model: CloudBench.catalog.models[0])
            }
        }
        let on = PaintMenu(hand(slot)).sections.flatMap(\.rows).filter(\.isOn).map(\.act)
        #expect(on == [source == .machine ? .engine(.turbo) : source == .device ? .device : .cloud])
        #expect(PaintChip(hand(slot)).source == source)
    }

    @Test("An engine says what it lacks, else how long it takes, else how many steps it has")
    func details() throws {
        var clock = ImageGenClock()
        clock.learn(ImageGenAsk(prompt: "a"), on: Self.arch, seconds: 41)
        let rows = PaintMenu(hand(seen: seen(true, missing: [Self.kleinFile]), clock: clock)).sections[0].rows
        #expect(rows.map(\.isLacking) == [false, false, true])
        #expect(rows[0].detail?.contains("41") == true && rows[1].detail?.contains("8") == true)
        #expect(rows[2].detail == ImageGenWords.engineUnavailable(.fast, missing: 1))
    }

    @Test("An empty stage offers nothing that whoever is to paint cannot make")
    func starters() {
        var slot = ImageGenSlot(endpoint: Self.arch)
        #expect(ImageGenBrief.starters(for: slot).map(\.id) == ImageGenBrief.starters.map(\.id))
        slot.setDevice()
        #expect(!ImageGenBrief.starters(for: slot).contains { $0.id == "cutout" })
    }

    @Test("The page that sets a computer up leads back to the device, which paints meanwhile")
    func firstPage() throws {
        for name in ["offer", "working", "trouble", "impossible", "nobody"] {
            let plain = try #require(FirstPicture.staged(name)).read(by: .init())
            let page = try #require(FirstPicture.staged(name)).read(by: .init(device: .ready, wantsComputer: true))
            #expect(page.button == plain.button && page.second?.act == .device, "\(name)")
        }
        let ready = try #require(FirstPicture.staged("ready")).read(by: .init(device: .ready))
        #expect(ready.second?.act != .device)
    }

    @Test("A computer that is away says so and is still the one to choose, for it may only be asleep")
    func away() {
        let hand = hand(seen: seen(false))
        let section = PaintMenu(hand).sections[0]
        #expect(section.title == ImageGenJobWords.notAnswering(machine: "arch"))
        #expect(section.rows.allSatisfy { !$0.isLacking })
        let chip = PaintChip(hand)
        #expect(chip.isAway && chip.note == section.title && chip.named.hasPrefix("arch"))
        #expect(hand.ready == [.device, .cloud])
    }

    @Test("A picture that comes home goes to the computer, and to the device only where that would not paint it")
    func home() {
        #expect(hand().home(for: nil) == .machine)
        #expect(hand(seen: seen(false)).home(for: ImageGenAsk(prompt: "a")) == .device)
        #expect(hand(machine: false).home(for: ImageGenAsk(prompt: "a")) == .device)
        let two = ImageGenAsk(prompt: "a", references: [ImageGenReference(path: "/a"), ImageGenReference(path: "/b")])
        #expect(hand(machine: false).home(for: two) == nil)
        #expect(hand(seen: seen(false)).home(for: two) == .machine)
        #expect(hand(machine: false, device: nil).home(for: nil) == nil)
        #expect(hand().home(for: two.finishing(ImageGenReference(path: "/a"), at: .twoK)) == nil)
    }

    @Test("The device leaves only decisions that change its picture, and the computer's come back untouched")
    func onlyLiveDecisions() {
        var slot = slot {
            $0.setAspect(.portrait)
            $0.setDetail(.fine)
            $0.setNegative("text")
            $0.setCutout(true)
        }
        slot.setDevice()
        #expect(ImageGenField.allCases.filter(slot.applies) == [.engine])
        #expect(ImageGenField.allCases.filter(slot.shows) == [.engine])
        #expect(!slot.cutoutApplies && !slot.negativeApplies && slot.seedApplies && slot.referenceLimit == 1)
        #expect(slot.frame == (512, 512))
        let ask = ImageGenDesk(slot: slot).ask("a fox")
        #expect(ask.source == .device && ask.aspect == .square && ask.negative.isEmpty && !ask.cutout)

        slot.advance(.engine)
        #expect(slot.source == .machine && slot.engine == .quality)
        #expect(slot.aspect == .portrait && slot.detail == .fine && slot.negative == "text" && slot.cutout)
    }

    @Test("One is chosen at a time, whichever way they are gone through")
    func exclusive() {
        let model = CloudBench.catalog.models[0]
        var slot = slot()
        slot.setCloud(.twoK, model: model)
        slot.setDevice()
        #expect(slot.source == .device && slot.cloud == nil)
        slot.setCloud(.twoK, model: model)
        #expect(slot.source == .cloud && !slot.onDevice)
        slot.setEngine(.fast)
        #expect(slot.source == .machine)
    }

    @Test("Asking again for one the device painted leaves the computer's shape and engine as they were")
    func recall() {
        var desk = ImageGenDesk(slot: slot { $0.setAspect(.landscape) })
        desk.recall(ImageGenAsk(prompt: "a fox").onThisDevice)
        #expect(desk.slot.source == .device && desk.slot.aspect == .landscape && desk.slot.promptDraft == "a fox")
        desk.recall(ImageGenAsk(prompt: "a cat", aspect: .portrait))
        #expect(desk.slot.source == .machine && desk.slot.aspect == .portrait)
    }

    @Test("The device paints first only where it was chosen or where there is no computer")
    func whoStarts() {
        #expect(ImageGenSlot.startsOnDevice(chosen: false, isReady: true, hasMachine: false))
        #expect(!ImageGenSlot.startsOnDevice(chosen: false, isReady: true, hasMachine: true))
        #expect(ImageGenSlot.startsOnDevice(chosen: true, isReady: true, hasMachine: true))
        #expect(!ImageGenSlot.startsOnDevice(chosen: true, isReady: false, hasMachine: true))
    }

    @Test("An ask moves between the three and is only ever one of them's")
    func moves() {
        let ask = ImageGenAsk(prompt: "a fox", aspect: .portrait)
        #expect(ask.onThisDevice.inCloud(.oneK).source == .cloud)
        #expect(ask.inCloud(.oneK).onThisDevice.source == .device)
        #expect(ask.onThisDevice.onMachine.source == .machine)
        #expect(ask.onThisDevice.onMachine.onDevice == nil)
    }

    @Test("The same words painted by two of them belong together, whichever two they are")
    func pairs() {
        func side(_ name: String, _ ask: ImageGenAsk, on endpoint: ImageGenEndpoint) -> CloudPair.Side {
            CloudPair.Side(
                .made(
                    ImageGenPicture(
                        path: "/tmp/\(name).png", prompt: ask.prompt, engine: .quality, mode: .generate, aspect: .square,
                        seconds: 1, seed: 1, ask: ask, machine: endpoint.address, tile: name)), ask: ask)
        }
        let fox = ImageGenAsk(prompt: "a fox")
        let draft = side("draft", fox.onThisDevice, on: DeviceImageGen.endpoint)
        let large = side("large", fox, on: Self.arch)
        #expect(CloudPair.other(of: draft, on: [draft, large])?.id == "large")
        #expect(CloudPair.other(of: large, on: [large, draft])?.id == "draft")
        #expect(CloudPair.other(of: draft, on: [draft, side("again", fox.onThisDevice, on: DeviceImageGen.endpoint)]) == nil)
    }
}
