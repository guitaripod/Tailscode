import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let noon = Date(timeIntervalSince1970: 1_800_000_000)

private func made(_ hash: String, _ subject: String, _ session: String, _ title: String) -> WorkCommit {
    WorkCommit(
        hash: hash, short: String(hash.prefix(8)), subject: subject, at: noon.addingTimeInterval(-600),
        root: "/home/m/Tailscode", sessionID: session, title: title, directory: "/home/m/Tailscode", files: 1,
        paths: ["Sources/\(session).swift"], pushed: true)
}

private let ledger = ShippedSearch.Index(
    entries: ShippedSearch.merged(
        [
            made("a1b2c3d4e5", "Hold a chat at 120 Hz while it scrolls", "s1", "scrolling drops frames"),
            made("b2c3d4e5f6", "Make the sidebar chat menu compact", "s2", "menu is too tall"),
            made("c3d4e5f6a7", "Keep the chat pill's width when its model changes", "s3", "composer jumps"),
            made("d4e5f6a7b8", "Read the tailnet's machines once per launch", "s4", "tailnet is slow"),
        ].map { ShippedSearch.Entry(profileID: "arch", profileName: "arch", commit: $0) }),
    outcomes: [.init(profileID: "arch", name: "arch", coverage: .read(complete: true))])

private final class SlowModel: NeuralGistTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [String] = []
    let answer: String
    let takes: Duration

    init(_ answer: String = "{\"best\": [2], \"why\": \"It made the menu compact.\"}", takes: Duration = .milliseconds(30)) {
        self.answer = answer
        self.takes = takes
    }

    var asked: [String] { lock.withLock { bodies } }

    func post(_ url: URL, body: Data) async throws -> Data {
        let text = String(decoding: body, as: UTF8.self)
        lock.withLock { bodies.append(text) }
        try await Task.sleep(for: takes)
        return try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": answer]]]])
    }
}

private final class PickingDevice: ShippedDeviceReader, @unchecked Sendable {
    let name = NeuralGistDeviceWords.appleIntelligence
    let place = "this iPhone"
    private let lock = NSLock()
    private var picks = 0
    private var may = true
    let isAvailable = true
    let isWarm = false

    var mayTell: Bool {
        get { lock.withLock { may } }
        set { lock.withLock { may = newValue } }
    }

    var asked: Int { lock.withLock { picks } }

    func tell(fitting make: @escaping @Sendable (Int) -> NeuralGistAsk?) async -> (ask: NeuralGistAsk, text: String)? {
        nil
    }

    /// How long a pick takes, which is half of how long the device then rests.
    let takes: Duration

    init(takes: Duration = .milliseconds(40)) { self.takes = takes }

    func pick(_ ask: ShippedAsk) async -> ShippedAsk.Verdict? {
        lock.withLock { picks += 1 }
        try? await Task.sleep(for: takes)
        return ask.read("{\"best\": [1], \"why\": \"It holds the chat at full rate.\"}")
    }
}

private final class Faces: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [ShippedLive.Face] = []

    func add(_ face: ShippedLive.Face) { lock.withLock { held.append(face) } }
    var all: [ShippedLive.Face] { lock.withLock { held } }
    var last: ShippedLive.Face? { all.last }
}

private let penny = ImageGenHelper(address: "http://127.0.0.1:8081", model: "pennyroyal", label: "Pennyroyal")

private func desk(
    _ model: SlowModel, helper: ImageGenHelper? = penny, ready: Bool = true,
    device: PickingDevice? = nil
) -> ShippedDesk {
    let desk = ShippedDesk(
        transport: model, clock: { Date() }, helper: { helper }, isOn: { true }, isReady: { _ in ready },
        device: { device })
    desk.place(ledger)
    return desk
}

private struct DeadServer: NeuralGistTransport {
    func post(_ url: URL, body: Data) async throws -> Data { throw URLError(.cannotConnectToHost) }
}

private final class Held: @unchecked Sendable {
    private let lock = NSLock()
    private var helper: ImageGenHelper
    init(_ helper: ImageGenHelper) { self.helper = helper }
    var value: ImageGenHelper {
        get { lock.withLock { helper } }
        set { lock.withLock { helper = newValue } }
    }
}

private func live(_ desk: ShippedDesk, _ faces: Faces) -> ShippedLive {
    ShippedLive(desk: desk, sources: { [] }, places: { [] }, deliver: { faces.add($0) })
}

/// The box as a person types into it. Keys come from the interface, whose work runs ahead of
/// background work; typed at a test's own priority, the box's matching and reading wait behind
/// every other test the runner has queued, for most of a minute on a busy machine.
extension ShippedLive {
    fileprivate func typed(_ text: String) async {
        await Task(priority: .userInitiated) { self.type(text) }.value
    }

    fileprivate func submitted(_ text: String) async {
        await Task(priority: .userInitiated) { self.submit(text) }.value
    }
}

/// Types the words a letter at a time, each keystroke landing before the last one's pause could
/// end, as a quick hand does, however late a loaded machine wakes the test between them.
private func type(_ words: String, into live: ShippedLive) async {
    await Task(priority: .userInitiated) {
        var typed = ""
        for letter in words {
            typed.append(letter)
            live.type(typed)
        }
    }.value
}

private func settle(_ faces: Faces, until done: (ShippedLive.Face) -> Bool) async {
    _ = await waitUntil { faces.last.map(done) ?? false }
}

@Suite("Shipped rows follow the typing, and a model reads them once it settles", .serialized)
struct ShippedLiveTests {
    @Test("a word typed at speed is read once, after the pause, with who is reading said only while they are")
    func onceAfterThePause() async {
        let model = SlowModel()
        let desk = desk(model)
        let faces = Faces()
        let box = live(desk, faces)
        await type("chat", into: box)
        await settle(faces) { $0.isRanked }
        #expect(model.asked.count == 1)
        #expect(model.asked.first?.contains("They typed: chat\\nCommits") == true)
        let plain = faces.all.first { $0.query == "chat" && $0.board != nil }
        #expect(plain?.rows.count == 3 && plain?.isRanked == false)
        let last = faces.last
        #expect(last?.query == "chat")
        #expect(last?.rows.first?.id == plain?.rows.dropFirst().first?.id)
        #expect(last?.rows.first?.why == "It made the menu compact.")
        #expect(last?.note == "Read by Pennyroyal on this device")
        let readings = faces.all.filter(\.isReading)
        #expect(readings.count == 1 && readings.first?.note == "Pennyroyal is reading these…")
        #expect(faces.all.allSatisfy { $0.query.count >= ShippedLive.fewestLetters || $0.board == nil })
    }

    @Test("the same words over the same commits are never asked twice, and Return after a reading asks nothing")
    func neverTwice() async {
        let model = SlowModel()
        let desk = desk(model)
        let faces = Faces()
        let box = live(desk, faces)
        await type("chat", into: box)
        await settle(faces) { $0.isRanked }
        #expect(model.asked.count == 1)
        await box.typed("chat ")
        await type("chat menu", into: box)
        await box.typed("chat")
        await settle(faces) { $0.query == "chat" && $0.isRanked }
        #expect(faces.last?.isRanked == true && faces.last?.query == "chat")
        await box.submitted("Chat")
        await settle(faces) { $0.query == "Chat" && $0.isRanked }
        #expect(faces.last?.isRanked == true)
        #expect(model.asked.count == 1)
        #expect(desk.requests == 1)
    }

    @Test("a keystroke while the model reads takes the question back, and nothing about the old words is drawn after it")
    func keystrokeTakesItBack() async {
        let model = SlowModel(takes: .milliseconds(400))
        let desk = desk(model)
        let faces = Faces()
        let box = live(desk, faces)
        await box.typed("chat")
        await settle(faces) { $0.isReading }
        let cut = faces.all.count
        await box.typed("tailnet")
        await settle(faces) { $0.query == "tailnet" && $0.board != nil && !$0.isReading }
        #expect(faces.all.dropFirst(cut).allSatisfy { $0.query == "tailnet" })
        #expect(faces.last?.rows.map(\.commit.short) == ["d4e5f6a7"])
        #expect(faces.last?.isReading == false)
        #expect(model.asked.count == 1)
    }

    @Test("too few letters show nothing and ask nothing; Return searches any word")
    func fewLetters() async {
        let model = SlowModel()
        let desk = desk(model)
        let faces = Faces()
        let box = live(desk, faces)
        await box.typed("ch")
        try? await Task.sleep(for: .milliseconds(300))
        #expect(faces.all.allSatisfy { $0.board == nil })
        await box.submitted("hz")
        await settle(faces) { $0.board != nil }
        #expect(faces.last?.rows.map(\.commit.short) == ["a1b2c3d4"])
        box.stop()
        #expect(faces.last?.board == nil)
        #expect(model.asked.isEmpty)
    }

    @Test("with no model filed, the device's own reads, rests after, and is not asked while it may not work")
    func deviceReads() async {
        let model = SlowModel()
        let device = PickingDevice()
        let desk = desk(model, helper: nil, device: device)
        let faces = Faces()
        let box = live(desk, faces)
        await type("chat", into: box)
        await settle(faces) { $0.isRanked }
        #expect(device.asked == 1 && model.asked.isEmpty)
        #expect(faces.last?.note == "Read by Apple Intelligence on this iPhone")
        #expect(faces.last?.invites == false)
        #expect(desk.deviceRest > 0)
        device.mayTell = false
        await type("menu", into: box)
        await settle(faces) { $0.query == "menu" && $0.board != nil }
        #expect(device.asked == 1)
        #expect(faces.last?.query == "menu" && faces.last?.isReading == false)
    }

    @Test("the device's own reads before a model the app filed, and after one picked by hand", arguments: [false, true])
    func whoReadsFirst(byHand: Bool) async {
        let model = SlowModel()
        let device = PickingDevice(takes: .seconds(2))
        var filed = penny
        filed.chosenByHand = byHand
        let desk = desk(model, helper: filed, device: device)
        let faces = Faces()
        let box = live(desk, faces)
        await box.submitted("chat")
        await settle(faces) { $0.isRanked }
        #expect(device.asked == (byHand ? 0 : 1) && model.asked.count == (byHand ? 1 : 0))
        guard !byHand else { return }
        await box.submitted("ch")
        await settle(faces) { $0.query == "ch" && $0.isRanked }
        #expect(device.asked == 1 && model.asked.count == 1, "while the device rests the filed one reads")
    }

    @Test("a filed model that gives no answer hands the reading to the device, and is then left alone")
    func silentFallsToDevice() async {
        let device = PickingDevice()
        var picked = penny
        picked.chosenByHand = true
        let filed = picked
        let desk = ShippedDesk(
            transport: DeadServer(), clock: { Date() }, helper: { filed }, isOn: { true }, isReady: { _ in true },
            device: { device })
        desk.place(ledger)
        let faces = Faces()
        let box = live(desk, faces)
        await box.submitted("chat")
        await settle(faces) { $0.isRanked }
        #expect(device.asked == 1)
        guard case .device = await desk.reader() else {
            Issue.record("the silent server is asked again")
            return
        }
    }

    @Test("switching the Studio's use of the model off keeps what it picked")
    func studioSwitchKeepsPicks() async {
        let held = Held(penny)
        let desk = ShippedDesk(
            transport: SlowModel(), clock: { Date() }, helper: { held.value }, isOn: { true }, isReady: { _ in true },
            device: { nil })
        desk.place(ledger)
        let faces = Faces()
        await live(desk, faces).submitted("chat")
        await settle(faces) { $0.isRanked }
        let board = await desk.board(query: "chat", sources: [])
        #expect(desk.kept(board) != nil)
        held.value.enabled = false
        held.value.chosenByHand = true
        NotificationCenter.default.post(name: YourModelStore.didChange, object: nil)
        #expect(desk.kept(board) != nil)
        held.value.model = "another"
        NotificationCenter.default.post(name: YourModelStore.didChange, object: nil)
        #expect(desk.kept(board) == nil)
    }

    @Test("a filed model out of memory hands the reading to the device rather than loading it")
    func asleepFallsToDevice() async {
        let model = SlowModel()
        let device = PickingDevice()
        let desk = desk(model, ready: false, device: device)
        let faces = Faces()
        let box = live(desk, faces)
        await box.submitted("chat")
        await settle(faces) { $0.isRanked }
        #expect(model.asked.isEmpty && device.asked == 1)
    }

    @Test("when nobody could read the rows the person is asked to set a model up, until they say not now")
    func invites() async {
        UserDefaults.standard.removeObject(forKey: ShippedSetting.inviteKey)
        defer { UserDefaults.standard.removeObject(forKey: ShippedSetting.inviteKey) }
        let model = SlowModel()
        let desk = desk(model, helper: nil)
        let faces = Faces()
        let box = live(desk, faces)
        await box.submitted("chat")
        await settle(faces) { $0.invites }
        #expect(faces.last?.invites == true && faces.last?.offer == nil)
        box.declineInvite()
        #expect(faces.last?.invites == false && faces.last?.shows == true)
        #expect(!desk.invites)
        await box.submitted("chat menu")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(faces.last?.invites == false)
        #expect(model.asked.isEmpty)
    }
}
