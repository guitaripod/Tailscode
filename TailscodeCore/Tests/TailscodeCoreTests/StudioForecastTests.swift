import Foundation
import Testing

@testable import TailscodeCore

@Suite("What iOS is given to say while this app is not running")
struct StudioForecastTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let arch = ImageGenEndpoint(host: "arch")
    private let mac = ImageGenEndpoint(host: "mac")

    /// One the machine has taken: being painted when it says since when, else in line.
    private func job(
        _ words: String, on endpoint: ImageGenEndpoint? = nil, began: TimeInterval? = nil, step: Int? = nil,
        takes expected: TimeInterval? = 15, asked: TimeInterval = 0, ahead: Int = 0,
        batch: ImageGenBatch? = nil
    ) -> ImageGenJob {
        var job = ImageGenJob(
            endpoint: endpoint ?? arch, ask: ImageGenAsk(prompt: words), seed: 1,
            askedAt: now.addingTimeInterval(-asked), batch: batch, expected: expected,
            phase: .waiting(ahead: ahead))
        job.confirmed = true
        if let began {
            job.startedAt = now.addingTimeInterval(-began)
            job.phase = .painting
        }
        if let step { job.progress = ImageGenProgress(stage: .painting, step: step, steps: 8) }
        return job
    }

    private func plan(
        _ jobs: [ImageGenJob], clip: ForgeJob? = nil, on renderer: String = "arch",
        clock: ImageGenClock = ImageGenClock(), left: TimeInterval = 0
    ) -> [StudioForecast] {
        StudioForecast.plan(
            jobs, clip: clip, on: ForgeEndpoint(host: renderer), clock: clock,
            left: now.addingTimeInterval(-left), now: now)
    }

    /// In how many seconds each is said, by the words it is about.
    private func times(_ plan: [StudioForecast]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: plan.map { ($0.title, $0.at.timeIntervalSince(now)) })
    }

    @Test("nothing is said while nothing is out, nor before the app has stopped hearing for itself")
    func quiet() {
        #expect(plan([]).isEmpty)
        var failed = job("a fox")
        failed.phase = .failed("no")
        #expect(plan([failed]).isEmpty)
        #expect(times(plan([job("a fox", began: 5)])) == ["a fox": 30])
        #expect(times(plan([job("a fox", began: 5, asked: 40)], left: 28)) == ["a fox": 14])
        #expect(
            times(plan([job("a fox", began: 5, asked: 8)], left: 600)) == ["a fox": 22],
            "one asked for from a notice has the app awake for as long again")
    }

    @Test("every press has a moment of its own, one after another on a machine and side by side on two")
    func inLine() {
        let line = [
            job("one", began: 5), job("two", ahead: 1), job("elsewhere", on: mac, takes: 40),
            job("three", ahead: 2),
        ]
        #expect(times(plan(line, left: 60)) == ["one": 30, "two": 30, "elsewhere": 44, "three": 44])
        let long = plan((0..<10).map { job("\($0)", asked: 60, ahead: $0) }, left: 60)
        #expect(long.map(\.title) == (0..<10).map { "\($0)" })
        #expect(times(long)["9"] == 165, "a tenth of a long wait is what a guess may be off by")
        #expect(long.allSatisfy { $0.news == .ready && $0.body == StudioCardWords.overdue && !$0.isClip })
        #expect(times(plan([job("theirs first", asked: 60, ahead: 2)], left: 60)) == ["theirs first": 49.5])
    }

    @Test("a press that asked for several is said once, when the last of them should be here")
    func several() throws {
        let batch = ImageGenBatch(id: "press", index: 0, of: 4, landed: 1)
        let press = [
            job("a fox", began: 5, asked: 90, batch: batch), job("a fox", asked: 90, ahead: 1, batch: batch),
            job("a fox", asked: 90, ahead: 2, batch: batch),
        ]
        let only = try #require(plan(press, left: 60).first)
        #expect(plan(press, left: 60).count == 1)
        #expect(only.id == ImageGenArrival.id(of: press[0]))
        #expect(only.at.timeIntervalSince(now) == 44)
        let carried = try #require(ImageGenArrival(carried: ImageGenArrival.carried(id: only.id)))
        #expect(carried.id == only.id && carried.picture == nil)
    }

    @Test("how far along it is counts for more than when it began")
    func aColdStart() {
        var loading = job("a fox", began: 14, asked: 60)
        loading.progress = ImageGenProgress(stage: .loading)
        #expect(times(plan([loading], left: 60)) == ["a fox": 19], "the model is not even there yet")
        #expect(times(plan([job("a fox", began: 14, step: 4, asked: 60)], left: 60)) == ["a fox": 11.5])
        #expect(times(plan([job("a fox", began: 90, asked: 100)], left: 100)) == ["a fox": 4], "any moment")
        var collecting = job("a fox", began: 9, takes: nil, asked: 60)
        collecting.phase = .collecting
        #expect(times(plan([collecting], left: 60)) == ["a fox": 4])
    }

    @Test("a kind nobody has timed is judged by its own pace or its engine's, or nothing is said")
    func untimed() {
        #expect(plan([job("a fox", began: 20, takes: nil), job("next", ahead: 1)]).isEmpty)
        #expect(plan([job("a fox", began: 20, step: 1, takes: nil)]).isEmpty, "too early to tell")
        #expect(
            times(plan([job("a fox", began: 20, step: 4, takes: nil, asked: 60)], left: 60)) == ["a fox": 24])
        var clock = ImageGenClock()
        clock.learn(ImageGenAsk(prompt: "a hen", size: .quick), on: arch, seconds: 10)
        let larger = plan([job("a fox", takes: nil, asked: 60)], clock: clock, left: 60)
        #expect(larger.count == 1 && larger[0].at.timeIntervalSince(now) > 14)
    }

    @Test("what the machine never took is not called ready")
    func unanswered() throws {
        let batch = ImageGenBatch(id: "press", index: 0, of: 2)
        var second = job("a fox", ahead: 1, batch: batch)
        second.confirmed = false
        second.phase = .sending
        let half = try #require(plan([job("a fox", began: 1, batch: batch), second]).first)
        #expect(half.news == .unanswered)
        #expect(half.body == "arch has not picked this up yet. Tap to try again.")
        #expect(half.at.timeIntervalSince(now) == 30)
        let late = try #require(plan([second], left: 40).first)
        #expect(late.at.timeIntervalSince(now) == 30, "it was asked for after the app was left")
        var clip = ForgeJob(recipe: ForgeRecipe(prompt: "a train"), expected: 60)
        clip.submitting(at: now)
        clip.announce("minted")
        #expect(plan([], clip: clip).map(\.news) == [.unanswered])
        #expect(plan([], clip: clip).first?.id == "clip-minted")
    }

    @Test("a clip shares its machine's line with the pictures")
    func aClip() {
        var clip = ForgeJob(recipe: ForgeRecipe(prompt: "a train"), expected: 60)
        #expect(plan([], clip: clip).isEmpty, "a draft is not out")
        clip.submitting(at: now.addingTimeInterval(-90))
        clip.accepted(promptID: "p")
        #expect(times(plan([], clip: clip, left: 80)) == ["a train": 66])
        let behind = plan([job("a fox", asked: 80, ahead: 1)], clip: clip, left: 80)
        #expect(times(behind) == ["a train": 66, "a fox": 82.5])
        #expect(behind.first { $0.isClip }?.title == "a train")
        let apart = plan([job("a fox", asked: 80)], clip: clip, on: "mac", left: 80)
        #expect(times(apart) == ["a train": 66, "a fox": 19])
        let first = plan([job("a fox", began: 5, asked: 95)], clip: clip, left: 80)
        #expect(times(first) == ["a train": 77, "a fox": 14])
    }

    @Test("one that was said is not said again, and one that hardly moved is left alone")
    func covered() throws {
        let one = try #require(plan([job("a fox", began: 5)]).first)
        let later = StudioForecast(
            id: one.id, title: one.title, body: one.body, news: one.news, isClip: false,
            at: one.at.addingTimeInterval(9))
        #expect(one.isCovered(by: one, now: now))
        #expect(!later.isCovered(by: one, now: now))
        #expect(later.isCovered(by: one, now: one.at), "it has gone off")
        let other = StudioForecast(
            id: one.id, title: one.title, body: "", news: .unanswered, isClip: false, at: one.at)
        #expect(!one.isCovered(by: other, now: one.at), "that it is on its way after all is news")
    }
}
