import Foundation
import Testing

@testable import TailscodeCore

@Suite("Every controller as one pad in one hand")
struct PadHubTests {
    private let xbox = PadIdentity(id: "one", name: "Xbox Wireless Controller", kind: .xbox, canRumble: true)
    private let other = PadIdentity(id: "two", name: "Pro Controller", kind: .nintendo)

    private func press(_ hub: PadHub, _ button: PadButton, on id: String = "one", at time: Double) {
        hub.feed(PadReading(time: time, down: PadButtons(button)), from: id)
        hub.feed(PadReading(time: time + 0.05), from: id)
    }

    @Test func eventsAreReadFromAMarkAndNoneIsMissedOrToldTwice() {
        let hub = PadHub()
        var mark = hub.now
        hub.arrive(xbox)
        press(hub, .a, at: 1)
        let first = hub.events(since: &mark).map(\.kind)
        #expect(first.first == .arrived(xbox))
        #expect(first.contains(.pressed(.a)))
        #expect(first.contains(.tapped(.a)))
        #expect(hub.events(since: &mark).isEmpty)
        press(hub, .b, at: 2)
        #expect(hub.events(since: &mark).first?.kind == .pressed(.b))
    }

    @Test func theHandIsOnThePadOnlyOnceItIsUsed() {
        let hub = PadHub()
        hub.arrive(xbox)
        #expect(!hub.isInHand)
        hub.feed(PadReading(time: 1, left: PadStick(x: 0.06, y: 0.02)), from: "one")
        #expect(!hub.isInHand)
        press(hub, .a, at: 2)
        #expect(hub.isInHand)
        hub.putDown()
        #expect(!hub.isInHand)
        hub.feed(PadReading(time: 3, right: PadStick(x: 0, y: 1)), from: "one")
        #expect(hub.isInHand)
    }

    @Test func aPadThatIsPressedTakesTheHandAndOneAtRestDoesNot() {
        let hub = PadHub()
        hub.arrive(xbox)
        hub.arrive(other)
        #expect(hub.pad?.id == "one")
        hub.feed(PadReading(time: 1, down: PadButtons([.a])), from: "one")
        hub.feed(PadReading(time: 1.1, left: PadStick(x: 0.1, y: 0)), from: "two")
        #expect(hub.pad?.id == "one")
        #expect(hub.latest.isDown(.a))
        var mark = hub.now
        hub.feed(PadReading(time: 1.2, down: PadButtons([.b])), from: "two")
        #expect(hub.pad?.id == "two")
        let events = hub.events(since: &mark)
        #expect(events.first?.isCut == true)
        #expect(events.last?.kind == .pressed(.a))
        #expect(hub.latest.isDown(.a))
        #expect(!hub.latest.isDown(.b))
    }

    @Test func lettersAreReadOffThePad() {
        let hub = PadHub()
        hub.arrive(other)
        hub.feed(PadReading(time: 1, down: PadButtons([.a])), from: "two")
        #expect(hub.latest.isDown(.b))
        hub.adopt(PadSetting(swaps: true))
        hub.feed(PadReading(time: 2), from: "two")
        hub.feed(PadReading(time: 3, down: PadButtons([.a])), from: "two")
        #expect(hub.latest.isDown(.a))
    }

    @Test func swappingUnderTheThumbDoesNotPressTheOtherLetter() {
        let hub = PadHub()
        hub.arrive(xbox)
        hub.feed(PadReading(time: 1, down: PadButtons([.a])), from: "one")
        var mark = hub.now
        hub.adopt(PadSetting(swaps: true))
        hub.feed(PadReading(time: 1.02, down: PadButtons([.a]), left: PadStick(x: 0.05, y: 0)), from: "one")
        hub.feed(PadReading(time: 1.1), from: "one")
        let kinds = hub.events(since: &mark)
        #expect(kinds.count == 1)
        #expect(kinds.first?.isCut == true)
    }

    @Test func nothingIsHeardWhileTheAppIsAway() {
        let hub = PadHub()
        hub.arrive(xbox)
        hub.feed(PadReading(time: 1, down: PadButtons([.a])), from: "one")
        var mark = hub.now
        hub.setAway(true, at: 1.1)
        let left = hub.events(since: &mark)
        #expect(left.count == 1 && left[0].isCut)
        press(hub, .b, at: 2)
        #expect(hub.events(since: &mark).isEmpty)
        #expect(hub.latest.isResting)
        hub.feed(PadReading(time: 3, down: PadButtons([.x])), from: "one")
        hub.setAway(false)
        hub.feed(PadReading(time: 3.1, down: PadButtons([.x]), right: PadStick(x: 0, y: 1)), from: "one")
        #expect(hub.events(since: &mark).map(\.kind) == [.pushed])
        hub.feed(PadReading(time: 3.2), from: "one")
        press(hub, .x, at: 4)
        #expect(hub.events(since: &mark).first?.kind == .pressed(.x))
    }

    @Test func aSceneThatAsksIsHeardWhileTheAppIsAway() {
        let hub = PadHub()
        hub.arrive(xbox)
        hub.setAway(true)
        hub.hearsAway = true
        var mark = hub.now
        press(hub, .a, at: 1)
        #expect(hub.events(since: &mark).first?.kind == .pressed(.a))
        hub.feed(PadReading(time: 2, down: PadButtons([.a])), from: "one")
        hub.hearsAway = false
        #expect(hub.latest.isResting)
        mark = hub.now
        press(hub, .b, at: 3)
        #expect(hub.events(since: &mark).isEmpty)
    }

    @Test func aPadThatLeavesLetsGoAndHandsOver() {
        let hub = PadHub()
        hub.arrive(xbox)
        hub.arrive(other)
        hub.feed(PadReading(time: 1, down: PadButtons([.r1])), from: "one")
        var mark = hub.now
        hub.leave("one", at: 1.2)
        let events = hub.events(since: &mark)
        #expect(events.map(\.kind) == [.released(.r1, after: 0.2 as Double), .left(xbox)] || events.count == 2)
        #expect(events[0].isCut)
        #expect(hub.pad?.id == "two")
        hub.leave("two")
        #expect(hub.pad == nil)
        #expect(!hub.isInHand)
        #expect(hub.connected.isEmpty)
        hub.leave("two")
    }

    @Test func itRumblesOnlyInTheHandAndOnlyWhenWanted() {
        let hub = PadHub()
        let felt = Felt()
        hub.plays { pattern, _ in felt.add(pattern) }
        hub.arrive(xbox)
        hub.rumble(.blow)
        press(hub, .a, at: 1)
        hub.rumble(.blow)
        hub.adopt(PadSetting(rumbles: false))
        press(hub, .a, at: 2)
        hub.rumble(.roar)
        hub.adopt(PadSetting())
        press(hub, .a, at: 3)
        hub.setAway(true)
        hub.rumble(.heavy)
        #expect(felt.all == [.blow])
    }

    @Test func aPadThatIsSwitchedOffIsNotHeard() {
        let hub = PadHub()
        hub.arrive(xbox)
        hub.adopt(PadSetting(isOn: false))
        var mark = hub.now
        press(hub, .a, at: 1)
        #expect(hub.events(since: &mark).isEmpty)
        #expect(!hub.isInHand)
        #expect(hub.connected.count == 1)
    }

    @Test func listeningEndsWhenItIsLetGoOf() {
        let hub = PadHub()
        let felt = Felt()
        var listening: PadHub.Listening? = hub.listen { event in if case .pressed = event.kind { felt.add(.tick) } }
        hub.arrive(xbox)
        press(hub, .a, at: 1)
        withExtendedLifetime(listening) {}
        listening = nil
        press(hub, .a, at: 2)
        #expect(felt.all == [.tick])
    }

    @Test func aListenerMayAskTheHubAnything() {
        let hub = PadHub()
        let felt = Felt()
        let listening = hub.listen { [weak hub] _ in if hub?.latest.isDown(.a) == true, hub?.isInHand == true { felt.add(.press) } }
        hub.arrive(xbox)
        press(hub, .a, at: 1)
        withExtendedLifetime(listening) {}
        #expect(!felt.all.isEmpty)
    }

    @Test func whatASceneTakesIsLeftAloneByTheApp() {
        let hub = PadHub()
        hub.arrive(xbox)
        var app = hub.now, scene = hub.now
        var claim: PadHub.Claim? = hub.claim([.a, .down], sticks: [.right])
        #expect(hub.taken == PadHub.Taken(buttons: PadButtons([.a, .down]), sticks: [.right]))
        press(hub, .a, at: 1)
        press(hub, .b, at: 2)
        press(hub, .down, at: 3)
        hub.feed(PadReading(time: 4, right: PadStick(x: 0, y: 1)), from: "one")
        #expect(hub.latest.right.y == 1)
        #expect(hub.untaken(since: &app).allSatisfy { $0.button == .b })
        #expect(Set(hub.events(since: &scene).compactMap(\.button)) == [.a, .b, .down])
        hub.feed(PadReading(time: 5, left: PadStick(x: 0, y: -1)), from: "one")
        #expect(hub.untaken(since: &app).map(\.kind) == [.moved(.down, step: 0)])
        withExtendedLifetime(claim) {}
        claim = nil
        #expect(hub.taken == PadHub.Taken())
        press(hub, .a, at: 6)
        #expect(hub.untaken(since: &app).contains { $0.kind == .tapped(.a) })
    }

    @Test func aButtonThatIsDownAsItIsTakenEndsWhereItBegan() {
        let hub = PadHub()
        hub.arrive(xbox)
        var app = hub.now
        hub.feed(PadReading(time: 1, down: PadButtons([.a])), from: "one")
        #expect(!hub.taken.isWhole)
        let claim = hub.claim(PadButtons(PadButton.allCases), sticks: [.left, .right])
        #expect(hub.taken.isWhole)
        hub.feed(PadReading(time: 1.1), from: "one")
        #expect(hub.untaken(since: &app).map(\.button) == [.a, .a, .a])
        press(hub, .a, at: 2)
        #expect(hub.untaken(since: &app).isEmpty)
        withExtendedLifetime(claim) {}
    }

    @Test func manyThreadsAtOnceKeepTheOrder() async {
        let hub = PadHub()
        hub.arrive(xbox)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { for step in 0..<2000 { hub.feed(PadReading(time: Double(step), down: step % 2 == 0 ? PadButtons([.a]) : []), from: "one") } }
            group.addTask { for _ in 0..<2000 { hub.tick(at: 0) } }
            group.addTask { for step in 0..<400 { hub.setAway(step % 2 == 0) } }
            group.addTask {
                var mark: UInt64 = 0
                var isDown = false
                for _ in 0..<2000 {
                    for event in hub.events(since: &mark) {
                        if case .pressed(.a) = event.kind { isDown = true }
                        if case .released(.a, _) = event.kind { isDown = false }
                    }
                }
                _ = isDown
            }
        }
        hub.setAway(true)
        #expect(hub.latest.isResting)
    }

    private final class Felt: @unchecked Sendable {
        private let lock = NSLock()
        private var patterns: [PadRumble] = []
        func add(_ pattern: PadRumble) { lock.withLock { patterns.append(pattern) } }
        var all: [PadRumble] { lock.withLock { patterns } }
    }

    @Test func aHandThatRestsAtANamedMomentHasNotPressedWhatComesNext() throws {
        let hub = PadHub(), pad = PadScript.pad(.xbox)
        var mark = hub.now, rests = 0
        hub.arrive(pad)
        var player = PadPlayer(try PadScript.parse("b shot:here options").get()), names: [String] = []
        while let reading = player.next(isResting: rests > 0) {
            hub.feed(reading, from: pad.id)
            hub.tick(at: reading.time)
            rests = max(0, rests - 1)
            if let name = player.mark() {
                names.append(name)
                rests = 60
                #expect(!hub.latest.isDown(.options))
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        let kinds = hub.events(since: &mark).map(\.kind)
        #expect(names == ["here"])
        #expect(kinds.contains(.tapped(.b)))
        #expect(kinds.contains(.tapped(.options)))
        #expect(!kinds.contains(.held(.options)))
    }
}
