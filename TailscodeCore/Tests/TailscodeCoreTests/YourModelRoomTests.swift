import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// The model inside a device, as the page meets it.
private final class InsideModel: NeuralGistDeviceModel, @unchecked Sendable {
    let name = NeuralGistDeviceWords.appleIntelligence
    let place = "this iPhone"
    private let lock = NSLock()
    private var stands: BuiltInModel
    private var asks = 0
    let mayTell: Bool
    let isWarm = false

    init(_ stands: BuiltInModel = .ready, mayTell: Bool = true) {
        self.stands = stands
        self.mayTell = mayTell
    }

    var standing: BuiltInModel {
        get { lock.withLock { stands } }
        set { lock.withLock { stands = newValue } }
    }
    var isAvailable: Bool { standing == .ready }
    var asked: Int { lock.withLock { asks } }

    func tell(fitting make: @escaping @Sendable (Int) -> NeuralGistAsk?) async -> (ask: NeuralGistAsk, text: String)? {
        lock.withLock { asks += 1 }
        guard let ask = make(NeuralGistAsk.logBudget), let parts = ask.parts else { return nil }
        let names = parts.indices.map { "\"Did part \($0 + 1)\"" }.joined(separator: ", ")
        return (ask, "{\"title\": \"Made the demo film\", \"now\": \"The film is cut to the beat.\", \"stages\": [\(names)]}")
    }
}

private final class SilentServer: NeuralGistTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var posts = 0
    var asked: Int { lock.withLock { posts } }
    func post(_ url: URL, body: Data) async throws -> Data {
        lock.withLock { posts += 1 }
        throw URLError(.cannotConnectToHost)
    }
}

/// Tailscode's own model being set up, without a byte fetched.
private final class Keeper: OwnModelKeeping, @unchecked Sendable {
    private let lock = NSLock()
    private var held: OwnModelState
    private var watcher: (@Sendable (OwnModelState) -> Void)?
    private var did: [String] = []
    let size: Int64 = 1_313_989_819
    let canLend = true

    init(_ state: OwnModelState) { held = state }

    var state: OwnModelState { lock.withLock { held } }
    var said: [String] { lock.withLock { did } }

    func stand(_ state: OwnModelState) {
        lock.withLock { held = state }
        lock.withLock { watcher }?(state)
    }

    func watch(_ handler: @escaping @Sendable (OwnModelState) -> Void) -> UUID {
        lock.withLock { watcher = handler }
        return UUID()
    }

    func unwatch(_ id: UUID) { lock.withLock { watcher = nil } }
    func setUp(lends: Bool) { lock.withLock { did.append("setUp \(lends)") } }
    func pause() { lock.withLock { did.append("pause") } }
    func resume() { lock.withLock { did.append("resume") } }
    func remove() { lock.withLock { did.append("remove") } }
    func setLends(_ on: Bool) { lock.withLock { did.append("lends \(on)") } }
}

extension DeviceStores {
    @Suite("The Your model page at work", .serialized)
    struct YourModelRoomTests {
        private func fresh() {
            ImageGenStore.remember(helper: nil)
            YourModelRoom.forget()
        }

        private func desk(_ device: InsideModel?) -> NeuralGistDesk {
            let desk = NeuralGistDesk(transport: SilentServer(), helper: { YourModelStore.current() }, isOn: { true })
            desk.useDevice(device)
            return desk
        }

        private func wait(_ room: YourModelRoom, _ done: (YourModelRoom.Reading) -> Bool) async -> YourModelRoom.Reading {
            for _ in 0..<400 {
                let now = room.reading
                if done(now) { return now }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return room.reading
        }

        private let arch = YourModelServer(
            address: "http://arch:8081", software: "llama-swap", machine: "arch",
            models: [
                YourModelCandidate(
                    address: "http://arch:8081", model: "flint", name: "Flint", parameters: 27, running: true, pinned: true,
                    software: "llama-swap", machine: "arch"),
                YourModelCandidate(
                    address: "http://arch:8081", model: "basalt", name: "Basalt", parameters: 70, running: false,
                    software: "llama-swap", machine: "arch"),
            ])

        @Test func theSampleIsToldWithWhatTheAgentAnswered() {
        for parted in [true, false] {
            let ask = NeuralGistSample.ask(parted: parted)
            #expect(ask?.user.contains("The first tap lands exactly on the riff") == true)
        }
    }

    @Test func aPhoneShowsItsOwnWritingOnceAndSaysHowLongItTook() async {
            fresh()
            defer { fresh() }
            let inside = InsideModel()
            let desk = desk(inside)
            let room = YourModelRoom(device: .iPhone, desk: desk, own: nil, survey: { _ in [] })
            #expect(room.reading.show.stage == .example && !room.reading.show.title.isEmpty)
            room.look([], profiles: [])
            let told = await wait(room) { $0.show.stage == .told }
            #expect(told.show.title == "Made the demo film" && told.show.took?.contains("steps read in") == true)
            #expect(told.page.title == "Apple Intelligence writes for you")
            #expect(told.groups.first?.writers.first?.isChosen == true)
            #expect(told.uses == [.inShort, .clean, .shipped])
            let again = YourModelRoom(device: .iPhone, desk: desk, own: nil, survey: { _ in [] })
            again.look([], profiles: [])
            _ = await wait(again) { $0.show.stage == .told && !$0.isLooking }
            #expect(inside.asked == 1, "a page opened twice asks once")
        }

        @Test func aWarmDeviceIsNotAskedForShow() async {
            fresh()
            defer { fresh() }
            let inside = InsideModel(mayTell: false)
            let room = YourModelRoom(device: .iPhone, desk: desk(inside), own: nil, survey: { _ in [] })
            room.look([], profiles: [])
            let after = await wait(room) { !$0.isLooking }
            #expect(after.show.stage == .example && inside.asked == 0)
        }

        @Test func pickingAnotherAndGoingBackToTheDevice() async {
            fresh()
            defer { fresh() }
            let room = YourModelRoom(
                device: .mac, desk: desk(InsideModel()), own: nil, transport: SilentServer(), survey: { [arch] _ in [arch] })
            room.look([], profiles: [])
            let found = await wait(room) { $0.groups.count == 2 }
            #expect(found.groups.map(\.title) == ["This Mac", "arch · llama-swap"])
            #expect(found.groups[1].writers.first?.detail.contains("stands in") == true, "found by itself, it only stands in")
            #expect(found.groups[1].writers.allSatisfy { !$0.isChosen })
            room.choose("http://arch:8081|basalt")
            let asleep = await wait(room) { $0.page.action?.kind == .load }
            #expect(asleep.page.title == "Basalt is not loaded" && asleep.show.stage == .example)
            #expect(asleep.suggestion?.model == "flint")
            room.press(.load)
            _ = await wait(room) { $0.show.stage == .failed }
            #expect(room.reading.show.stage == .failed)
            room.choose("device")
            let back = await wait(room) { $0.page.title == "Apple Intelligence writes for you" && $0.show.stage == .told }
            #expect(back.groups[0].writers[0].isChosen && back.show.stage == .told)
            #expect(YourModelStore.current()?.model == "basalt" && YourModelStore.current()?.isChosenByHand == false)
        }

        @Test func switchingAppleIntelligenceOnIsSeenWithoutAReopen() async {
            fresh()
            defer { fresh() }
            let inside = InsideModel(.off)
            let room = YourModelRoom(device: .iPad, desk: desk(inside), own: nil, survey: { _ in [] })
            room.look([], profiles: [])
            #expect(await wait(room) { $0.page.action?.kind == .openSettings }.page.action?.kind == .openSettings)
            #expect(room.press(.openSettings) == false, "the client opens the system's settings")
            inside.standing = .ready
            StoreNotice.post(NeuralGistDesk.didChange)
            #expect(await wait(room) { $0.show.stage == .told }.page.tone == .ready)
        }

        @Test func settingUpTheOwnModelFollowsItAllTheWay() async {
            fresh()
            defer { fresh() }
            let keeper = Keeper(.absent)
            let room = YourModelRoom(device: .linux, desk: desk(nil), own: keeper, transport: SilentServer(), survey: { _ in [] })
            room.look([], profiles: [])
            #expect(await wait(room) { $0.page.action?.kind == .setUpOwn && !$0.isLooking }.own == nil)
            room.press(.setUpOwn)
            keeper.stand(.fetching(OwnModelDownload(done: 1, total: 4, perSecond: 0)))
            #expect(await wait(room) { $0.page.progress != nil }.page.progress == 0.25)
            room.press(.pause)
            YourModelStore.choose(OwnModel.candidate(), byHand: true)
            keeper.stand(.ready(OwnModelReady(graphics: nil, lends: true, bytes: 1_280_835_840)))
            let ready = await wait(room) { $0.own != nil && $0.page.tone == .ready }
            #expect(ready.page.title == "Tailscode's model writes for you" && ready.own?.lends == true)
            #expect(ready.uses.contains(.studio))
            room.setLends(false)
            room.removeOwn()
            #expect(keeper.said == ["setUp true", "pause", "lends false", "remove"])
        }

        @Test func theLinesOfTheShowStandForTheWholeTurn() {
            let lines = YourModelShow.lines
            #expect(lines.count == 7 && Set(lines.map(\.text)).count == 7 && lines.allSatisfy { !$0.text.isEmpty })
        }
    }
}
