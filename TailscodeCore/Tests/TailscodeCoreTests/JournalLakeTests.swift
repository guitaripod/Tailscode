import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("The lake over the Journal is made of the page and moves by what happens to it")
struct JournalLakeTests {
    private typealias Fixtures = JournalFixtures

    private func run(_ director: inout JournalLakeDirector, from start: Double, for seconds: Double) -> JournalLakeFrame {
        var frame = JournalLakeFrame()
        for step in 0...Int(seconds * 60) { frame = director.frame(at: start + Double(step) / 60) }
        return frame
    }

    @Test("the same page always makes the same land, and the ridge is high where the work was")
    func land() {
        let page = JournalDemo.page(.day(Fixtures.today.adding(days: -9, calendar: .journal)), now: Date(timeIntervalSince1970: 1_800_000_000))
        let lake = JournalLake(page)
        #expect(lake == JournalLake(page))
        for ridge in [lake.near, lake.middle, lake.far] {
            let isLevel = ridge.allSatisfy { (0...1.05).contains($0) }
            #expect(ridge.count == JournalLake.samples && isLevel)
        }
        let counts = page.hours.map(\.changes)
        let busiest = counts.firstIndex(of: counts.max() ?? 0) ?? 0
        let high = lake.height(at: (Double(busiest) + 0.5) / 24), low = lake.height(at: 3.5 / 24)
        #expect(high > low + 0.2)
        #expect(lake.lights.count == page.changes && lake.lights.count { $0.isUnsent } == page.unsent)
        let isInside = lake.lights.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.lift) }
        #expect(isInside)
    }

    @Test("a page of thousands of changes has no more lights than can be told apart")
    func manyLights() {
        let entries = (0..<4_000).map { Fixtures.entry("\($0)", "Change", at: Fixtures.at(Double($0) / 4_000 * 14)) }
        let lake = JournalLake(Fixtures.page(JournalEvidence(commits: entries)))
        #expect(lake.lights.count <= JournalLake.mostLights + 1 && lake.lights.count > 100)
    }

    @Test("the sun stands at now while the day is lived, and over its busiest hour once it is over")
    func rest() {
        let page = Fixtures.page(Fixtures.busy)
        #expect(abs(JournalLake(page).rest - 14.5 / 24) < 0.01)
        let over = JournalGather.page(.day(Fixtures.today), from: Fixtures.busy, now: Fixtures.at(1, day: 3), calendar: Fixtures.calendar)
        let rest = JournalLake(over).rest
        #expect(rest == 9.5 / 24 || rest == 10.5 / 24)
    }

    @Test("daylight: night at both ends, noon in the middle, and again on every day of a week")
    func daylight() {
        #expect(JournalLake.daylight(at: 0, days: 1) == 0 && JournalLake.daylight(at: 1, days: 1) == 0)
        #expect(JournalLake.daylight(at: 0.5, days: 1) == 1)
        for day in 0..<7 {
            #expect(JournalLake.daylight(at: (Double(day) + 0.5) / 7, days: 7) > 0.99)
            #expect(JournalLake.daylight(at: (Double(day) + 0.05) / 7, days: 7) == 0)
        }
    }

    @Test("every phase has its weather, and a page already counted is never covered in mist")
    func weather() {
        #expect(JournalWeather(.gathering, hasPage: false) == .mist && JournalWeather(.gathering, hasPage: true) == .clear)
        #expect(JournalWeather(.writing, hasPage: true) == .aurora && JournalWeather(.plain(.hot), hasPage: true) == .clear)
        #expect(JournalWeather(.unreachable, hasPage: false) == .fog && JournalWeather(.quiet, hasPage: true) == .still)
    }

    @Test("the land rises out of the mist, the lights come while it is written, and go when it is done")
    func acts() {
        var director = JournalLakeDirector()
        director.weather(.mist, at: 0)
        let misty = run(&director, from: 0, for: 3)
        #expect(misty.mist > 0.9 && misty.rise < 0.2)
        director.show(JournalLake(Fixtures.page(Fixtures.busy)), isSame: false, at: 3)
        director.weather(.aurora, at: 3)
        director.stroke(at: 3)
        let lit = run(&director, from: 3, for: 6)
        #expect(lit.rise > 0.95 && lit.aurora > 0.95 && lit.mist < 0.1 && abs(lit.sun - 14.5 / 24) < 0.02)
        director.weather(.clear, at: 9)
        let done = run(&director, from: 9, for: 14)
        #expect(done.aurora < 0.01 && director.pace(at: 23) == .calm)
    }

    @Test("a finger takes the sun at once and lets it go back")
    func held() {
        var director = JournalLakeDirector()
        director.show(JournalLake(Fixtures.page(Fixtures.busy)), isSame: false, at: 0)
        director.weather(.clear, at: 0)
        _ = run(&director, from: 0, for: 6)
        director.hold(0.1, at: 6)
        let held = run(&director, from: 6, for: 0.5)
        #expect(abs(held.sun - 0.1) < 0.02 && held.grip > 0.9 && director.pace(at: 6.5) == .full)
        director.hold(nil, at: 6.5)
        let back = run(&director, from: 6.5, for: 4)
        #expect(abs(back.sun - 14.5 / 24) < 0.02 && back.grip < 0.01)
    }

    @Test("with less motion nothing moves: no ripple, no run of the sun, and it stops drawing")
    func still() {
        var director = JournalLakeDirector()
        director.isStill = true
        director.show(JournalLake(Fixtures.page(Fixtures.busy)), isSame: false, at: 0)
        director.weather(.aurora, at: 0)
        director.drop(x: 0.5, y: 0.8, at: 0)
        let first = director.frame(at: 0)
        #expect(first.rise == 1 && first.aurora == 1 && first.ripples.isEmpty && first.turn == 1)
        #expect(director.frame(at: 5).time == first.time && director.pace(at: 5) == .still)
    }

    @Test("a frame late by a minute moves the picture by a step, not by a minute")
    func lateFrame() {
        var director = JournalLakeDirector()
        director.weather(.mist, at: 0)
        _ = director.frame(at: 0)
        director.weather(.clear, at: 60)
        #expect(director.frame(at: 60).mist > 0.5)
        #expect(director.frame(at: 60).time <= 0.2)
    }
}
