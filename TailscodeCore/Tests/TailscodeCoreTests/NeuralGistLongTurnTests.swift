import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// Answers every ask the way a model that reads its log does: the stretch it was given, told in
/// stages of about eighty steps, each named after the steps it covers.
final class StretchTransport: NeuralGistTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [String] = []
    private var taken: [String] = []
    private var failing = false
    var fitsUnder: Int?
    /// Counts a stretch from one, as a small model does.
    var countsFromOne = false

    var asked: [String] { lock.withLock { seen } }
    var answered: [String] { lock.withLock { taken } }
    var fails: Bool {
        get { lock.withLock { failing } }
        set { lock.withLock { failing = newValue } }
    }

    static func range(of ask: String) -> ClosedRange<Int>? {
        if let found = ask.firstMatch(of: /Log \(steps (\d+)-(\d+) of \d+/) { return Int(found.1)!...Int(found.2)! }
        return ask.firstMatch(of: /Log \((\d+) steps/).map { 1...Int($0.1)! }
    }

    func post(_ url: URL, body: Data) async throws -> Data {
        let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        let ask = (object?["messages"] as? [[String: Any]])?.last?["content"] as? String ?? ""
        lock.withLock { seen.append(ask) }
        if fails { throw URLError(.cannotConnectToHost) }
        if let fitsUnder, ask.count > fitsUnder { throw NeuralGistTooLong() }
        lock.withLock { taken.append(ask) }
        let range = Self.range(of: ask)!
        var stages: [[String: Any]] = []
        var from = range.lowerBound
        while from <= range.upperBound {
            let to = range.upperBound - from < 120 ? range.upperBound : from + 79
            stages.append(["says": "Did \(from) on", "to": countsFromOne ? to - range.lowerBound + 1 : to])
            from = to + 1
        }
        let content = try JSONSerialization.data(
            withJSONObject: ["title": "The long haul", "now": "Read to \(range.upperBound).", "stages": stages])
        return GistFixtures.completion(String(decoding: content, as: UTF8.self))
    }
}

enum LongTurn {
    /// Every step stands under exactly one stage, and there are as many as a turn that long is worth.
    static func expectWhole(_ gist: NeuralGist, steps: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!gist.isPartial && gist.stepCount == steps, sourceLocation: sourceLocation)
        #expect(gist.stages.first?.from == 1 && gist.stages.last?.to == steps, sourceLocation: sourceLocation)
        #expect(
            zip(gist.stages, gist.stages.dropFirst()).allSatisfy { $0.to + 1 == $1.from }, sourceLocation: sourceLocation)
        #expect(
            gist.stages.count <= NeuralGistPolicy.stageBounds(stepCount: steps).upperBound, sourceLocation: sourceLocation)
    }

    /// The heaviest stage's share of an even one's.
    static func lean(_ gist: NeuralGist) -> Double {
        Double(gist.stages.map(\.stepCount).max() ?? 0) * Double(gist.stages.count) / Double(max(gist.stepCount, 1))
    }
}

@Suite("A turn too long for one ask")
struct NeuralGistLongTurnTests {
    typealias G = GistFixtures

    private func eventually(_ what: @escaping @Sendable () -> Bool) async -> Bool { await waitUntil { what() } }

    private func desk(
        _ transport: any NeuralGistTransport, _ clock: GistClock = GistClock(), shelf: NeuralGistShelf? = nil
    ) -> NeuralGistDesk {
        NeuralGistDesk(
            transport: transport, clock: { clock.now }, helper: { G.helper }, isOn: { true }, isReady: { _ in true },
            shelf: shelf)
    }

    /// What a model has told of the turn so far; an outline is not a telling.
    private static func told(_ desk: NeuralGistDesk) -> NeuralGist? {
        desk.reading(for: "a").gist.flatMap { $0.isModelWritten ? $0 : nil }
    }

    private func shelf() -> (NeuralGistShelf, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tellings-\(UUID().uuidString)")
        return (NeuralGistShelf(folder: folder), folder)
    }

    private func numbers(_ asks: [String]) -> Set<Int> {
        var read: Set<Int> = []
        for line in asks.flatMap({ $0.split(separator: "\n") }) {
            guard let found = line.firstMatch(of: /^(\d+)(?:-(\d+))?\. (?:SAID|WORK)/) else { continue }
            let first = Int(found.1)!
            read.formUnion(first...(found.2.map { Int($0)! } ?? first))
        }
        return read
    }

    @Test func everyStepOfALongTurnIsReadAndStandsUnderAStage() async throws {
        let transport = StretchTransport()
        let desk = desk(transport)
        let model = G.model(rounds: 410, running: true)
        let steps = model.steps.count
        #expect(steps == 1_640)
        desk.want(key: "a", model: model)
        #expect(await eventually { Self.told(desk) != nil })
        let gist = try #require(desk.reading(for: "a").gist)
        LongTurn.expectWhole(gist, steps: steps)
        #expect(gist.stages.count >= 12)
        #expect(LongTurn.lean(gist) < 2.5)
        #expect(numbers(transport.asked) == Set(1...steps))
        #expect(transport.asked.count > 1 && transport.asked.count <= 8)
        #expect(!transport.asked.contains { $0.contains("left out") })
        #expect(gist.now == "Read to \(steps).")
    }

    @Test func aTurnThatGrowsKeepsItsStagesAndReadsOnlyWhatIsNew() async throws {
        let transport = StretchTransport()
        let clock = GistClock()
        let desk = desk(transport, clock)
        desk.want(key: "a", model: G.model(rounds: 300, running: true))
        #expect(await eventually { Self.told(desk)?.stepCount == 1_200 })
        let first = try #require(desk.reading(for: "a").gist)
        let before = transport.asked.count
        clock.advance(600)
        desk.want(key: "a", model: G.model(rounds: 306, running: true))
        #expect(await eventually { Self.told(desk)?.stepCount == 1_224 })
        let next = try #require(desk.reading(for: "a").gist)
        #expect(transport.asked.count == before + 1)
        let range = try #require(transport.asked.last.flatMap(StretchTransport.range(of:)))
        #expect(range == (first.stages.last!.from)...1_224)
        #expect(Array(next.stages.prefix(first.stages.count - 1)) == Array(first.stages.dropLast()))
        LongTurn.expectWhole(next, steps: 1_224)
    }

    /// Any way a turn may grow, any budget its server may have: the telling is of the whole turn, a
    /// stage never stands for a day, and no ask is longer than its budget by more than its frame.
    @Test(arguments: [3_000, 5_000, 7_000, 14_000])
    func howeverATurnGrowsItIsToldWhole(budget: Int) throws {
        var generator = SplitMix(seed: UInt64(budget))
        var told: NeuralGist?
        var rounds = 3
        while rounds < 420 {
            rounds += Int.random(in: 2...70, using: &generator)
            let model = G.model(rounds: rounds, running: true)
            let steps = model.steps.count
            let account = model.account()
            var asks = 0
            repeat {
                let ask = try #require(
                    NeuralGistAsk.make(
                        account: account, stepCount: steps, running: true, prompt: "ship", answer: nil, told: told,
                        language: "English", budget: budget))
                #expect(ask.user.count <= budget + 2_400)
                let ends = ask.ends.filter { _ in Int.random(in: 0..<6, using: &generator) == 0 } + [ask.stepCount]
                let stages = ends.map { ["says": "Did to \($0)", "to": $0] as [String: Any] }
                let data = try JSONSerialization.data(withJSONObject: ["title": "T", "now": "N", "stages": stages])
                let next = try #require(ask.read(String(decoding: data, as: UTF8.self), writer: "w", place: ""))
                #expect(next.stepCount > (told?.standing.last?.to ?? 0))
                told = next
                asks += 1
            } while told?.isPartial == true && asks < 60
            LongTurn.expectWhole(try #require(told), steps: steps)
        }
    }

    @Test func aStretchCountedFromOneIsPutWhereItBelongs() async throws {
        let transport = StretchTransport()
        transport.countsFromOne = true
        let desk = desk(transport)
        desk.want(key: "a", model: G.model(rounds: 300, running: true))
        #expect(await eventually { Self.told(desk) != nil })
        LongTurn.expectWhole(try #require(desk.reading(for: "a").gist), steps: 1_200)
    }

    @Test func aStageOfTheStoryToldAgainIsNotAStageOfTheStretch() throws {
        let kept = NeuralGist(
            title: "T", now: "N", stages: [.init(says: "Old", from: 1, to: 1_000)], stepCount: 1_000, running: true,
            isPartial: true, writer: "w", place: "", writtenAt: Date())
        let model = G.model(rounds: 300, running: true)
        let ask = try #require(
            NeuralGistAsk.make(
                account: model.account(), stepCount: 1_200, running: true, prompt: nil, answer: nil, told: kept,
                language: "English"))
        #expect(ask.from == 1_001 && !ask.isPartial)
        #expect(ask.user.contains("- steps 1-1000: Old") && ask.user.contains("Title so far: T"))
        #expect(ask.system.contains("steps 1001 to 1200 in order"))
        let gist = try #require(
            ask.read(
                #"{"title": "T", "now": "N", "stages": [{"says": "Old", "to": 1000}, {"says": "New", "to": 1100}, {"says": "Newer", "to": 1200}]}"#,
                writer: "w", place: ""))
        #expect(gist.stages.map(\.says) == ["Old", "New", "Newer"])
        LongTurn.expectWhole(gist, steps: 1_200)
    }

    @Test func aStretchThatFailsIsAskedForAgainAndNotTheOnesBeforeIt() async throws {
        let transport = StretchTransport()
        let clock = GistClock()
        let model = G.model(rounds: 410, running: true)
        let kept = NeuralGist(
            title: "T", now: "N", stages: [.init(says: "Old", from: 1, to: 1_000)], stepCount: 1_000, running: true,
            isPartial: true, writer: "w", place: "", writtenAt: Date())
        let (shelf, folder) = shelf()
        defer { try? FileManager.default.removeItem(at: folder) }
        shelf.keep(kept, for: "a", lastStep: model.steps[999].id)
        let resumed = desk(transport, clock, shelf: shelf)
        transport.fails = true
        resumed.want(key: "a", model: model)
        #expect(await eventually { transport.asked.count == 1 && !resumed.isBusy })
        #expect(Self.told(resumed) == nil)
        transport.fails = false
        clock.advance(NeuralGistPolicy.afterFailure + 1)
        resumed.want(key: "a", model: model)
        #expect(await eventually { Self.told(resumed) != nil })
        #expect(transport.asked.allSatisfy { StretchTransport.range(of: $0)!.lowerBound > 1_000 })
    }

    @Test func aLaunchGoesOnFromTheTellingOnFile() async throws {
        let (shelf, folder) = shelf()
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = StretchTransport()
        let model = G.model(rounds: 300, running: true)
        let before = desk(first, shelf: shelf)
        before.want(key: "a", model: model)
        #expect(await eventually { Self.told(before)?.stepCount == 1_200 })
        let told = try #require(before.reading(for: "a").gist)

        let second = StretchTransport()
        let after = desk(second, shelf: shelf)
        after.want(key: "a", model: model)
        #expect(await eventually { Self.told(after) != nil })
        #expect(after.reading(for: "a").gist?.stages == told.stages)
        #expect(second.asked.isEmpty)

        let grown = desk(second, shelf: shelf)
        grown.want(key: "a", model: G.model(rounds: 310, running: true))
        #expect(await eventually { Self.told(grown)?.stepCount == 1_240 })
        #expect(second.asked.count == 1)
    }

    @Test func aTellingOnFileIsOnlyForTheStepsItWasMadeOf() throws {
        let (shelf, folder) = shelf()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = G.model(rounds: 80)
        let gist = NeuralGist(
            title: "T", now: "N", stages: [.init(says: "All", from: 1, to: 320)], stepCount: 320, running: false,
            writer: "w", place: "", writtenAt: Date(timeIntervalSince1970: 1_000))
        shelf.keep(gist, for: "a", lastStep: model.steps[319].id)
        #expect(shelf.telling(for: "a", steps: model.steps) == gist)
        #expect(shelf.telling(for: "b", steps: model.steps) == nil)
        #expect(shelf.telling(for: "a", steps: Array(model.steps.dropFirst())) == nil)
        #expect(shelf.telling(for: "a", steps: Array(model.steps.prefix(100))) == nil)
        shelf.prune(now: Date().addingTimeInterval(NeuralGistShelf.keep + 60))
        #expect(shelf.telling(for: "a", steps: model.steps) == nil)
    }

    @Test func aShortTurnLeavesNothingOnFile() async throws {
        let (shelf, folder) = shelf()
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = desk(StretchTransport(), shelf: shelf)
        desk.want(key: "a", model: G.model(rounds: 20))
        #expect(await eventually { Self.told(desk) != nil })
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aModelThatOnlyNamesPartsReadsALongTurnToItsEndToo() throws {
        let model = G.model(rounds: 410, running: true)
        let account = model.account()
        var told: NeuralGist?
        var asks = 0
        repeat {
            let ask = try #require(
                NeuralGistAsk.makeParted(
                    account: account, stepCount: 1_640, running: true, prompt: "ship", answer: nil, told: told,
                    language: "English", budget: 9_000))
            let parts = try #require(ask.parts)
            #expect(parts.first?.from == ask.from && parts.last?.to == ask.stepCount)
            let names = parts.map { "Did \($0.from) on" }
            let data = try JSONSerialization.data(withJSONObject: ["title": "T", "now": "N", "stages": names])
            let next: NeuralGist = try #require(ask.read(String(decoding: data, as: UTF8.self), writer: "w", place: ""))
            told = next
            asks += 1
        } while told?.isPartial == true && asks < 20
        let gist = try #require(told)
        LongTurn.expectWhole(gist, steps: 1_640)
        #expect(gist.stages.count >= 12 && LongTurn.lean(gist) < 2.5)
    }

    @Test func aWindowTooLowForAStageStillHasTheOneTheTurnIsIn() {
        #expect(NeuralGistPane.rowsFitting(height: 355, rowHeight: 34) == 10)
        #expect(NeuralGistPane.rowsFitting(height: 340, rowHeight: 34) == 10)
        #expect(NeuralGistPane.rowsFitting(height: 12, rowHeight: 34) == 1)
        #expect(NeuralGistPane.rowsFitting(height: -200, rowHeight: 34) == 1)
        #expect(NeuralGistPane.rowsFitting(height: .infinity, rowHeight: 34) == 1)
        #expect(NeuralGistPane.rowsFitting(height: 300, rowHeight: 0) == 1)
    }

    @Test func aSurfaceWithFewerRowsFoldsTheStagesAndLosesNoStep() throws {
        let model = G.model(rounds: 300, running: true)
        let stages = (0..<15).map { NeuralGist.Stage(says: "Stage \($0)", from: $0 * 80 + 1, to: ($0 + 1) * 80) }
        let gist = NeuralGist(
            title: "T", now: "N", stages: stages, stepCount: 1_200, running: true, writer: "w", place: "",
            writtenAt: Date())
        let reading = NeuralGistDesk.Reading(phase: .told, gist: gist, writer: "w", place: "", refreshing: false)
        let whole = try #require(NeuralGistPane.make(reading: reading, model: model))
        #expect(whole.rows.count == 15)
        let few = try #require(NeuralGistPane.make(reading: reading, model: model, most: 6))
        #expect(few.rows.count == 6)
        #expect(few.rows.map(\.stepCount).reduce(0, +) == 1_200)
        #expect(few.rows.last?.says == "Stage 14" && few.rows.last?.mark == .now)
        #expect(few.rows.map(\.detours).reduce(0, +) == whole.rows.map(\.detours).reduce(0, +))
    }
}

/// A generator that gives the same run every time.
private struct SplitMix: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
