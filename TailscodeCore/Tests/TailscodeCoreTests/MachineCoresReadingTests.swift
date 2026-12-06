import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct MachineCoresReadingTests {
    private func cores(yielding: Bool, measured: Bool) -> MachineCores {
        var cores = MachineCoresFixture.cores
        cores.yielding = yielding
        cores.agents = yielding ? Array(8..<16) : Array(0..<16)
        if measured {
            cores.probe = MachineCores.Probe(
                at: Date(), scores: cores.cpus.map { .init(id: $0.id, score: $0.isEfficient ? 0.65 : 1) })
        }
        return cores
    }

    @Test func onlyAMachineThatCanLeaveCoresFreeShowsTheSection() {
        #expect(MachineCoresReading.isShown(cores(yielding: false, measured: false)))
        #expect(!MachineCoresReading.isShown(nil))
        #expect(!MachineCoresReading.isShown(MachineCores(platform: "macos", cpus: [], canYield: false, yielding: false, agents: [])))
    }

    /// Fast cores come first with a core's threads together, the efficient ones after a gap, and
    /// only the cores agents may use wear the accent.
    @Test func barsPutFastCoresFirstAndMarkWhoGetsThem() {
        let bars = MachineCoresReading.bars(cores(yielding: true, measured: true))
        #expect(bars.map(\.id) == Array(0..<16))
        #expect(bars.filter(\.startsCore).map(\.id) == [0, 2, 4, 6] + Array(8..<16))
        #expect(bars.filter(\.startsKind).map(\.id) == [8])
        #expect(bars.filter(\.isAgents).map(\.id) == Array(8..<16))
        #expect(bars.first?.height == 1)
        #expect(bars.last?.height == 0.65)
    }

    /// Before a measurement every bar stands at the same low height, so nothing is implied.
    @Test func unmeasuredBarsAreEvenAndEveryCoreIsTheAgentsWhenNotYielding() {
        let bars = MachineCoresReading.bars(cores(yielding: false, measured: false))
        #expect(Set(bars.map(\.height)) == [MachineCoresReading.unmeasuredHeight])
        #expect(bars.allSatisfy { $0.isAgents && !$0.measured })
    }

    @Test func wordsFollowTheSwitchAndTheMeasurement() {
        let off = cores(yielding: false, measured: false)
        #expect(MachineCoresReading.groupLabel(efficient: false, off) == "4 fast cores")
        #expect(MachineCoresReading.groupLabel(efficient: true, off) == "8 efficient cores")
        #expect(MachineCoresReading.measure(off) == "Measure")
        let on = cores(yielding: true, measured: true)
        #expect(MachineCoresReading.groupLabel(efficient: false, on) == "4 fast cores · yours")
        #expect(MachineCoresReading.groupLabel(efficient: true, on) == "8 efficient cores · agents")
        #expect(MachineCoresReading.measurement(on).contains("65"))
        #expect(MachineCoresReading.measure(on) == "Measure again")
    }

    /// The second switch shows only under the first, reads its time back, and while the person
    /// is away every core wears the accent and the fast ones are named the agents' for now.
    @Test func awayLendsTheFastCoresAndSaysSo() {
        var here = cores(yielding: true, measured: true)
        here.away = MachineCores.Away(available: true, enabled: true, after: 600, isAway: false)
        #expect(MachineCoresReading.showsAway(here))
        #expect(!MachineCoresReading.showsAway(cores(yielding: false, measured: true)))
        #expect(MachineCoresReading.awayDetail(here).hasPrefix("After 10 min with no input"))
        #expect(MachineCoresReading.awayStatus(here) == nil)

        var away = here
        away.away?.isAway = true
        away.agents = Array(0..<16)
        #expect(MachineCoresReading.bars(away).allSatisfy { $0.isAgents })
        #expect(MachineCoresReading.groupLabel(efficient: false, away) == "4 fast cores · lent to agents")
        #expect(MachineCoresReading.awayStatus(away) == "You're away.")
        #expect(MachineCoresReading.detail(away) == "Agents run on every core until you're back.")

        var nobody = here
        nobody.away?.available = false
        #expect(MachineCoresReading.awayStatus(nobody)?.hasPrefix("Nobody is signed in") == true)
        #expect(MachineCoresReading.afterChoices.map(MachineCoresReading.afterLabel).last == "1 h")
        #expect(MachineCoresReading.afterLabel(60) == "1 min")
    }
}
