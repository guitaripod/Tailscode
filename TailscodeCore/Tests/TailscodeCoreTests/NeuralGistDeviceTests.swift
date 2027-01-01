import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

final class GistDevice: NeuralGistDeviceModel, @unchecked Sendable {
    let name = NeuralGistDeviceWords.appleIntelligence
    let place = "this iPhone"
    private let lock = NSLock()
    private var available = true
    private var mayWork = true
    private var warm = false
    private var rests = true
    private var mute = false
    private var held: [NeuralGistAsk] = []
    private let clock: GistClock?
    private let takes: TimeInterval

    init(clock: GistClock? = nil, takes: TimeInterval = 0) {
        self.clock = clock
        self.takes = takes
    }

    var isAvailable: Bool {
        get { lock.withLock { available } }
        set { lock.withLock { available = newValue } }
    }

    var mayTell: Bool {
        get { lock.withLock { available && mayWork } }
        set { lock.withLock { mayWork = newValue } }
    }

    var isWarm: Bool {
        get { lock.withLock { warm } }
        set { lock.withLock { warm = newValue } }
    }

    var needsRest: Bool {
        get { lock.withLock { rests } }
        set { lock.withLock { rests = newValue } }
    }

    /// Whether it is asked and writes nothing.
    var isMute: Bool {
        get { lock.withLock { mute } }
        set { lock.withLock { mute = newValue } }
    }

    var asks: [NeuralGistAsk] { lock.withLock { held } }

    func tell(fitting make: @escaping @Sendable (Int) -> NeuralGistAsk?) async -> (ask: NeuralGistAsk, text: String)? {
        guard let ask = make(NeuralGistAsk.logBudget), let parts = ask.parts else { return nil }
        lock.withLock { held.append(ask) }
        clock?.advance(takes)
        if isMute { return nil }
        let names = parts.indices.map { "Did part \($0 + 1)" }
        let object: [String: Any] = ["title": "Shipping the film", "now": "Shipped it.", "stages": names]
        return (ask, String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self))
    }
}

final class GistSaid: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [String] = []
    var lines: [String] { lock.withLock { held } }
    func add(_ line: String) { lock.withLock { held.append(line) } }
}

@Suite("Ironwit in short on the device")
struct NeuralGistDeviceTests {
    typealias G = GistFixtures

    private func eventually(_ what: @escaping @Sendable () -> Bool) async -> Bool {
        await waitUntil { what() }
    }

    private func parted(_ model: NeuralBrainModel, budget: Int = NeuralGistAsk.logBudget) -> NeuralGistAsk? {
        NeuralGistAsk.makeParted(
            account: model.account(answer: "All shipped."), stepCount: model.steps.count,
            running: model.turn.outcome == .running, prompt: "ship the film", answer: "All shipped.",
            language: "English", budget: budget)
    }

    @Test func thePartsAreWhereTheAgentSpokeAndCoverTheTurn() throws {
        let model = G.model()
        let ask = try #require(parted(model))
        let parts = try #require(ask.parts)
        let bounds = NeuralGistPolicy.stageBounds(stepCount: 20)
        #expect(bounds.contains(parts.count))
        #expect(parts.first?.from == 1 && parts.last?.to == 20)
        #expect(zip(parts, parts.dropFirst()).allSatisfy { $0.to + 1 == $1.from })
        for (index, part) in parts.enumerated() {
            #expect(ask.user.contains("PART \(index + 1) (steps \(part.from)-\(part.to)):"))
        }
        #expect(ask.system.contains("exactly \(parts.count) names"))
        #expect(ask.system.contains("in the past tense") && !ask.system.contains("-ing."))
    }

    @Test func aRunningTurnsLastPartIsNamedAsGoingOn() throws {
        let ask = try #require(parted(G.model(rounds: 4, running: true)))
        #expect(ask.running && ask.system.contains("still running") && ask.system.contains("-ing"))
        #expect(!ask.user.contains("What it answered at the end"))
    }

    @Test func aLogTooLongIsReadAStretchAtATimeAndNoPartOfItIsBlind() throws {
        let model = G.model(rounds: 30)
        let whole = try #require(parted(model))
        let short = try #require(parted(model, budget: 1_200))
        let parts = try #require(short.parts)
        #expect(short.user.count < whole.user.count)
        #expect(!whole.isPartial && short.isPartial && short.from == 1)
        #expect(parts.last?.to == short.stepCount && short.stepCount < model.steps.count)
        let lines = short.user.split(separator: "\n").map(String.init)
        for index in parts.indices {
            let heading = try #require(lines.firstIndex { $0.hasPrefix("PART \(index + 1) ") })
            #expect(heading + 1 < lines.count && !lines[heading + 1].hasPrefix("PART "))
        }
    }

    @Test func anAnswerNamesEveryPartOrIsNoAnswer() throws {
        let ask = try #require(parted(G.model()))
        let parts = try #require(ask.parts)
        let names = parts.indices.map { "\"looked at part \($0 + 1)\"" }.joined(separator: ", ")
        let gist = try #require(
            ask.read(#"{"title": "Shipping the film.", "now": "The agent shipped it", "stages": [\#(names)]}"#, writer: "w", place: ""))
        #expect(gist.title == "Shipping the film" && gist.now == "Shipped it")
        #expect(gist.stages.map(\.from) == parts.map(\.from) && gist.stages.map(\.to) == parts.map(\.to))
        #expect(gist.stages.first?.says == "Looked at part 1")
        let short = parts.dropLast().indices.map { "\"part \($0)\"" }.joined(separator: ", ")
        #expect(ask.read(#"{"title": "T", "now": "N.", "stages": [\#(short)]}"#, writer: "w", place: "") == nil)
        let blank = parts.indices.map { $0 == 0 ? "\" \"" : "\"part\"" }.joined(separator: ", ")
        #expect(ask.read(#"{"title": "T", "now": "N.", "stages": [\#(blank)]}"#, writer: "w", place: "") == nil)
    }

    @Test func theTeamIsNotWhoTheSentenceIsAbout() {
        #expect(NeuralGistAsk.clean("The team is testing the fix", limit: 150, period: true) == "Testing the fix")
    }

    @Test func theDeviceRestsTwiceAsLongAsItsTellingTookAndAsLongAsARunningTurnWhenWarm() {
        #expect(NeuralGistDevicePolicy.rest(afterTaking: 4) == 8)
        #expect(NeuralGistDevicePolicy.rest(afterTaking: 4, warm: true) == 4 * NeuralGistPolicy.waitPerSecondTaken)
        #expect(NeuralGistDevicePolicy.rest(afterTaking: -1, warm: true) == 0)
    }

    @Test func aMacIsPacedForItsHeatOnlyOnceItIsHot() {
        typealias P = NeuralGistDevicePolicy
        #expect((0...3).map { P.mayWork(heat: $0, isMac: false) } == [true, true, false, false])
        #expect((0...3).map { P.mayWork(heat: $0, isMac: true) } == [true, true, true, false])
        #expect((0...3).map { P.isWarm(heat: $0, isMac: false) } == [false, true, true, true])
        #expect((0...3).map { P.isWarm(heat: $0, isMac: true) } == [false, false, true, true])
        #expect((0...3).map { P.needsRest(heat: $0, isMac: false) } == [true, true, true, true])
        #expect((0...3).map { P.needsRest(heat: $0, isMac: true) } == [false, false, true, true])
    }

    /// Each stretch takes an hour of the test's own clock, so one that rested would never end.
    @Test func aDeviceThatNeedsNoRestReadsALongTurnWithoutPausing() async throws {
        let clock = GistClock()
        let device = GistDevice(clock: clock, takes: 3_600)
        device.needsRest = false
        let duty = DeviceModelDuty()
        #expect(duty.begin())
        duty.end(restingUntil: .distantFuture)
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { clock.now }, helper: { nil }, isOn: { true }, isReady: { _ in true },
            duty: duty)
        desk.useDevice(device)
        let model = G.model(rounds: 410, running: true)
        desk.want(key: "a", model: model, prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(device.asks.count > 1 && device.asks.last?.stepCount == model.steps.count)
    }

    /// A stretch takes fifty seconds of the test's clock, and a turn nobody shows again is let go
    /// of after two minutes.
    @Test func aShortTurnBesideOneReadInManyStretchesIsToldBeforeItIsLetGo() async {
        let clock = GistClock()
        let device = GistDevice(clock: clock, takes: 50)
        device.needsRest = false
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { clock.now }, helper: { nil }, isOn: { true }, isReady: { _ in true },
            duty: DeviceModelDuty())
        desk.useDevice(device)
        desk.want(key: "long", model: G.model(rounds: 410, running: true), prompt: "ship the film")
        desk.want(key: "short", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "long").gist?.isModelWritten == true })
        #expect(await eventually { desk.reading(for: "short").gist?.isModelWritten == true })
        #expect(device.asks.count > 3 && device.asks.last?.total == 1_640)
    }

    @Test func aFiledModelThatGivesNoAnswerLeavesTheTurnToTheDevice() async {
        let transport = GistTransport()
        transport.fails = true
        let device = GistDevice()
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { G.picked }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(device)
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(desk.reading(for: "a").gist?.writer == NeuralGistDeviceWords.appleIntelligence)
        #expect(transport.asked.count == 1 && device.asks.count == 1)
        desk.want(key: "b", model: G.model(rounds: 6), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "b").gist?.isModelWritten == true })
        #expect(transport.asked.count == 1 && device.asks.count == 2)
    }

    @Test func aTurnNoModelMayTellNowIsToldWhenItIsShownAgainAndIsNotAFailure() async {
        let device = GistDevice()
        device.mayTell = false
        let said = GistSaid()
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { G.helper }, isOn: { true }, isReady: { _ in false })
        desk.useDevice(device)
        desk.onOutcome = { said.add($0) }
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { !said.lines.isEmpty && !desk.isBusy })
        #expect(said.lines == ["in short: waits, no model may write now"] && device.asks.isEmpty)
        device.mayTell = true
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(await eventually { said.lines.count == 2 })
        #expect(said.lines.last?.hasPrefix("in short: told 20 steps in ") == true)
        #expect(said.lines.allSatisfy { !$0.contains("film") && !$0.contains("Did part") })
    }

    @Test func aTurnShownWhileTheModelIsTidyingIsToldOnceItIsLetGo() async {
        let device = GistDevice()
        let duty = DeviceModelDuty()
        #expect(duty.begin())
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { nil }, isOn: { true }, isReady: { _ in true },
            duty: duty)
        desk.useDevice(device)
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        try? await Task.sleep(for: .milliseconds(80))
        #expect(device.asks.isEmpty)
        duty.end(restingUntil: Date())
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
    }

    @Test func withNoModelFiledTheDeviceTellsTheTurn() async throws {
        let transport = GistTransport()
        let device = GistDevice()
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { nil }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(device)
        let model = G.model()
        desk.want(key: "a", model: model, answer: "All shipped.", prompt: "ship the film", bringsWords: true)
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        let reading = desk.reading(for: "a")
        #expect(reading.writer == NeuralGistDeviceWords.appleIntelligence && reading.place == "this iPhone")
        #expect(reading.gist?.stages.first?.says == "Did part 1")
        #expect(device.asks.count == 1 && device.asks.first?.parts != nil && transport.asked.isEmpty)
        let pane = try #require(desk.pane(for: "a", model: model))
        #expect(pane.isModelWritten && pane.rows.map(\.stepCount).reduce(0, +) == 20)
        #expect(desk.heldModels == 0)
    }

    @Test func aModelPickedByHandWritesAndTheDeviceDoesNot() async {
        let transport = GistTransport()
        let device = GistDevice()
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { G.picked }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(device)
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(desk.reading(for: "a").gist?.writer == "Pennyroyal")
        #expect(device.asks.isEmpty && transport.asked.count == 1)
    }

    @Test func theDeviceWritesBeforeAModelTheAppFiledItself() async {
        let transport = GistTransport()
        let device = GistDevice()
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { G.helper }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(device)
        #expect(desk.teller?.name == NeuralGistDeviceWords.appleIntelligence)
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(desk.reading(for: "a").gist?.writer == NeuralGistDeviceWords.appleIntelligence)
        #expect(transport.asked.isEmpty && device.asks.count == 1)
    }

    @Test(arguments: ["hot", "resting", "silent"])
    func aModelTheAppFiledStandsInWhereTheDeviceDoesNotWrite(why: String) async {
        let transport = GistTransport()
        let clock = GistClock()
        let device = GistDevice(clock: clock, takes: why == "resting" ? 600 : 0)
        let desk = NeuralGistDesk(
            transport: transport, clock: { clock.now }, helper: { G.helper }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(device)
        device.mayTell = why != "hot"
        device.isMute = why == "silent"
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        if why == "resting" {
            desk.want(key: "b", model: G.model(rounds: 6), answer: "All shipped.", prompt: "ship the film")
            #expect(await eventually { desk.reading(for: "b").gist?.writer == "Pennyroyal" })
            #expect(device.asks.count == 1)
        } else {
            #expect(desk.reading(for: "a").gist?.writer == "Pennyroyal")
        }
        #expect(transport.asked.count == 1)
    }

    /// The model stays the same one; only who picked it changes, which is who writes first.
    @Test func pickingTheFiledModelByHandTellsTurnsAgain() async {
        let filed = Filed(G.helper)
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { filed.helper }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(GistDevice())
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        filed.helper = G.picked
        desk.settingsChanged()
        #expect(desk.reading(for: "a").gist == nil && desk.teller?.name == "Pennyroyal")
        desk.useDevice(nil)
        desk.want(key: "b", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "b").gist?.isModelWritten == true })
        filed.helper = G.helper
        desk.settingsChanged()
        #expect(desk.reading(for: "b").gist?.isModelWritten == true, "with no model in the device nothing changed")
    }

    private final class Filed: @unchecked Sendable {
        private let lock = NSLock()
        private var held: ImageGenHelper
        init(_ helper: ImageGenHelper) { held = helper }
        var helper: ImageGenHelper {
            get { lock.withLock { held } }
            set { lock.withLock { held = newValue } }
        }
    }

    @Test func aSmallModelIsGivenThePartsAndALargeOneFindsThem() {
        func gives(_ model: String, _ label: String? = nil) -> Bool {
            SmallModel.isGivenParts(ImageGenHelper(address: "http://127.0.0.1:1", model: model, label: label))
        }
        #expect(gives(OwnModel.alias) && gives("qwen3.5:4b") && gives("flint", "Qwen3.5 2B · Q4"))
        #expect(!gives("qwen38-27b") && !gives("pennyroyal") && !gives("qwen3.6-35b-a3b"))
    }

    @Test func aFiledSmallModelNamesThePartsOfATurn() async throws {
        let transport = GistTransport()
        let small = ImageGenHelper(address: "http://127.0.0.1:8081", model: "qwen3.5:2b")
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { small }, isOn: { true }, isReady: { _ in true })
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { transport.asked.count == 1 })
        #expect(transport.asked.first?.contains("PART 1 (steps 1-") == true)
    }

    @Test func aFiledModelOutOfMemoryLeavesTheTurnToTheDevice() async {
        let transport = GistTransport()
        let device = GistDevice()
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { G.helper }, isOn: { true }, isReady: { _ in false })
        desk.useDevice(device)
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(desk.reading(for: "a").gist?.writer == NeuralGistDeviceWords.appleIntelligence)
        #expect(transport.asked.isEmpty && device.asks.count == 1)
    }

    @Test func aTurnThatStaysHereIsToldByTheDeviceWhereTheFiledModelIsElsewhere() async {
        let transport = GistTransport()
        let device = GistDevice()
        let desk = NeuralGistDesk(
            transport: transport, clock: { Date() }, helper: { G.elsewhere }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(device)
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film", staysHere: true)
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        #expect(desk.reading(for: "a").gist?.writer == NeuralGistDeviceWords.appleIntelligence)
        #expect(transport.asked.isEmpty && device.asks.count == 1)
    }

    @Test func aDeviceThatMayNotWorkNowAsksNothingAndKeepsWhatItTold() async {
        let device = GistDevice()
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { nil }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(device)
        device.mayTell = false
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        try? await Task.sleep(for: .milliseconds(80))
        #expect(device.asks.isEmpty && desk.reading(for: "a").gist?.isModelWritten != true)
        device.mayTell = true
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { desk.reading(for: "a").gist?.isModelWritten == true })
        device.mayTell = false
        #expect(desk.reading(for: "a").gist?.isModelWritten == true)
        device.isAvailable = false
        #expect(desk.reading(for: "a").gist?.isModelWritten == false)
    }

    @Test func theSwitchOffOrAnOutlinePinSilencesTheDevice() async {
        let device = GistDevice()
        let off = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { nil }, isOn: { false }, isReady: { _ in true })
        off.useDevice(device)
        off.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        let pinned = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { nil }, isOn: { true }, isReady: { _ in true })
        pinned.useDevice(device)
        pinned.pinWriter(ImageGenHelper(address: "https://nobody.invalid", model: "none"))
        pinned.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        try? await Task.sleep(for: .milliseconds(80))
        #expect(device.asks.isEmpty && off.teller == nil && pinned.teller == nil)
        let forced = NeuralGistDesk(
            transport: GistTransport(), clock: { Date() }, helper: { G.helper }, isOn: { false }, isReady: { _ in true })
        forced.useDevice(device)
        forced.pinDevice()
        forced.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { forced.reading(for: "a").gist?.writer == NeuralGistDeviceWords.appleIntelligence })
    }

    @Test(arguments: [false, true])
    func theDeviceRestsBeforeItsNextTelling(warm: Bool) async {
        let clock = GistClock()
        let device = GistDevice(clock: clock, takes: 0.05)
        device.isWarm = warm
        let desk = NeuralGistDesk(
            transport: GistTransport(), clock: { clock.now }, helper: { nil }, isOn: { true }, isReady: { _ in true })
        desk.useDevice(device)
        let began = Date()
        desk.want(key: "a", model: G.model(), answer: "All shipped.", prompt: "ship the film")
        desk.want(key: "b", model: G.model(rounds: 6), answer: "All shipped.", prompt: "ship the film")
        #expect(await eventually { device.asks.count == 2 })
        #expect(Date().timeIntervalSince(began) >= NeuralGistDevicePolicy.rest(afterTaking: 0.05, warm: warm) * 0.9)
    }
}
