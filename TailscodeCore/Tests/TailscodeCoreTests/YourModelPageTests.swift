import Foundation
import Testing

@testable import TailscodeCore

@Suite("The Your model page says who writes and the one thing to press")
struct YourModelPageTests {
    private let picked = ImageGenHelper(address: "http://arch:8081", model: "flint", label: "Flint", chosenByHand: true)
    private let found = ImageGenHelper(address: "http://arch:8081", model: "flint", label: "Flint")

    private func page(
        _ device: ModelDevice, _ builtIn: BuiltInModel = .none, filed: ImageGenHelper? = nil, found: YourModelCandidate? = nil,
        looked: Bool = true, own: OwnModelState? = nil
    ) -> YourModelPage {
        YourModelPage.make(
            .init(device: device, builtIn: builtIn, filed: filed, found: found, hasLooked: looked, own: own, ownSize: 1_313_989_819))
    }

    private func candidate(running: Bool? = true, software: String = "llama-swap") -> YourModelCandidate {
        YourModelCandidate(
            address: "http://arch:8081", model: "flint", name: "Flint", running: running, software: software, machine: "arch")
    }

    @Test func aPhoneWithItsOwnModelHasNothingToDo() {
        for filed in [nil, found] {
            let page = page(.iPhone, .ready, filed: filed, looked: false)
            #expect(page.tone == .ready && page.title == "Apple Intelligence writes for you" && page.action == nil)
            #expect(page.facts.map(\.kind) == [.free, .stays, .offline, .rests])
            #expect(page.places.first(where: \.isThis)?.kind == .iPhone)
        }
    }

    @Test func aModelPickedByHandIsTheOneThatWrites() {
        let mine = page(.iPhone, .ready, filed: picked, found: candidate())
        #expect(mine.title == "Flint writes for you" && mine.body == "It runs on arch, one of your own computers.")
        let asleep = page(.mac, .ready, filed: picked, found: candidate(running: false))
        #expect(asleep.tone == .waiting && asleep.action?.kind == .load)
        let gone = page(.mac, .ready, filed: picked)
        #expect(gone.tone == .waiting && gone.action?.kind == .look && gone.body.hasPrefix("Arch may be off"))
        #expect(page(.mac, .ready, filed: picked, looked: false).tone == .ready, "before a look nothing is known to be wrong")
    }

    @Test func aDeviceOneStepAwayIsToldTheStep() {
        #expect(page(.iPad, .off).action?.kind == .openSettings)
        #expect(page(.iPhone, .gettingReady).tone == .working)
        #expect(page(.iPad, .needsUpdate).body.contains("iPadOS 26") && page(.iPad, .needsUpdate).action == nil)
        let old = page(.iPhone)
        #expect(old.tone == .waiting && old.action?.kind == .openSetup && old.body.contains("Linux computer"))
        #expect(old.places.first(where: \.isThis)?.kind == .older)
        #expect(page(.iPhone, looked: false).tone == .working)
        #expect(page(.iPhone, .off, filed: found, found: candidate()).tone == .ready, "a model found elsewhere writes meanwhile")
    }

    @Test func aLinuxComputerIsSetUpAtOnePress() {
        let offer = page(.linux, own: .absent)
        #expect(offer.action?.kind == .setUpOwn && offer.action?.title == "Set it up")
        #expect(offer.facts.first?.text == "1.31 GB to download, once" && offer.facts.contains { $0.kind == .removable })
        let half = OwnModelDownload(done: 650_000_000, total: 1_300_000_000, perSecond: 5_000_000)
        let going = page(.linux, own: .fetching(half))
        #expect(going.progress == 0.5 && going.action?.kind == .pause && going.body.hasSuffix("about 3 minutes left"))
        #expect(page(.linux, own: .paused(half)).action?.kind == .resume)
        #expect(page(.linux, own: .preparing).tone == .working && page(.linux, own: .failed(.offline)).action?.kind == .setUpOwn)
        #expect(page(.linux, own: .unfit(.memory)).body.contains("4 GB"))
        let mine = OwnModel.candidate().helper(chosenByHand: true)
        let ready = page(.linux, filed: mine, own: .ready(OwnModelReady(graphics: "GeForce RTX 4070", lends: true, bytes: 1)))
        #expect(ready.tone == .ready && ready.title == "Tailscode's model writes for you" && ready.body.contains("GeForce RTX 4070"))
        #expect(ready.action == nil && ready.places.first(where: \.isThis)?.kind == .linux)
        let another = page(.linux, filed: picked, found: candidate(), own: .absent)
        #expect(another.title == "Flint writes for you", "a model that is there is not talked over")
    }

    @Test func whichAppleDevicesHaveAModelInside() {
        let have = ["iPhone16,1", "iPhone16,2", "iPhone17,3", "iPhone18,4", "iPad13,4", "iPad13,16", "iPad14,8", "iPad15,3", "iPad16,1", "iPad17,2"]
        let lack = ["iPhone15,4", "iPhone11,2", "iPhone14,7", "iPad14,1", "iPad13,18", "iPad15,7", "iPad12,1", "iPod9,1", ""]
        #expect(have.allSatisfy(BuiltInModel.canRun) && !lack.contains(where: BuiltInModel.canRun))
    }
}
