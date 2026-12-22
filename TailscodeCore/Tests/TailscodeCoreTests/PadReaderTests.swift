import Foundation
import Testing

@testable import TailscodeCore

@Suite("What a hand did on a pad")
struct PadReaderTests {
    private func kinds(_ events: [PadEvent]) -> [PadEvent.Kind] { events.map(\.kind) }

    private func play(_ line: String, _ reader: inout PadReader, every beat: Double = 1.0 / 120) throws -> [PadEvent] {
        let script = try PadScript.parse(line).get()
        var events: [PadEvent] = []
        var last = script.reading(at: -1, clock: 0)
        for frame in 0...Int((script.lasts + 0.2) / beat) {
            let time = Double(frame) * beat
            let reading = script.reading(at: time, clock: time)
            if reading.down != last.down || reading.left != last.left || reading.right != last.right || reading.l2 != last.l2
                || reading.r2 != last.r2
            {
                events += reader.read(reading)
                last = reading
            } else {
                events += reader.tick(at: time)
            }
        }
        return events
    }

    @Test func aTapIsPressedTappedAndReleased() throws {
        var reader = PadReader()
        let events = try play("a", &reader)
        #expect(kinds(events).prefix(2) == [.pressed(.a), .tapped(.a)])
        guard case .released(.a, let after) = events[2].kind else { return #expect(Bool(false)) }
        #expect(abs(after - PadScript.tap) < 0.02)
        #expect(!reader.wantsTicks)
    }

    @Test func aHoldIsNoTap() throws {
        var reader = PadReader()
        let events = try play("hold:y:0.7", &reader)
        #expect(events.contains { $0.kind == .held(.y) })
        #expect(!events.contains { $0.kind == .tapped(.y) })
        let held = try #require(events.first { $0.kind == .held(.y) })
        #expect(abs(held.time - reader.feel.hold) < 0.02)
    }

    @Test func aHeldButtonIsStillReleasedOnce() throws {
        var reader = PadReader()
        let events = try play("hold:a:1.5 b", &reader)
        #expect(events.filter { if case .released(.a, _) = $0.kind { true } else { false } }.count == 1)
        #expect(events.filter { $0.kind == .tapped(.b) }.count == 1)
    }

    @Test func theCrossMovesAtOnceAndThenFasterAndFaster() throws {
        var reader = PadReader()
        let events = try play("hold:down:1.6", &reader)
        let moves = events.filter { if case .moved(.down, _) = $0.kind { true } else { false } }
        #expect(moves.count > 12)
        let gaps = zip(moves, moves.dropFirst()).map { $1.time - $0.time }
        #expect(abs(gaps[0] - reader.feel.firstRepeat) < 1e-9)
        #expect(zip(gaps.dropFirst(), gaps.dropFirst(2)).allSatisfy { $1 <= $0 + 1e-9 })
        #expect(gaps.allSatisfy { $0 >= reader.feel.fastest - 1e-9 })
        #expect(moves.enumerated().allSatisfy { $1.kind == .moved(.down, step: $0) })
    }

    @Test func movesDoNotDependOnHowOftenTimeIsTold() throws {
        var often = PadReader(), seldom = PadReader()
        let fine = try play("hold:right:1.2", &often, every: 1.0 / 240)
        let coarse = try play("hold:right:1.2", &seldom, every: 1.0 / 30)
        func moves(_ events: [PadEvent]) -> [Double] {
            events.compactMap { if case .moved(.right, let step) = $0.kind, step > 0 { $0.time } else { nil } }
        }
        #expect(moves(fine).count == moves(coarse).count)
        #expect(zip(moves(fine), moves(coarse)).allSatisfy { abs($0 - $1) < 1e-9 })
    }

    @Test func aStickAtRestSaysNothingAndAWholePushIsAWholePush() {
        var reader = PadReader()
        #expect(reader.read(PadReading(time: 1, left: PadStick(x: 0.1, y: -0.08), right: PadStick(x: -0.09, y: 0.1))).isEmpty)
        #expect(reader.snapshot.isResting)
        _ = reader.read(PadReading(time: 2, right: PadStick(x: 0.7, y: 0.7)))
        #expect(abs(reader.snapshot.right.length - 1) < 1e-9)
        #expect(abs(reader.snapshot.right.x - reader.snapshot.right.y) < 1e-9)
    }

    @Test func theRightStickSaysOnceThatItLeftItsRest() {
        var reader = PadReader()
        let first = reader.read(PadReading(time: 1, right: PadStick(x: 0, y: 0.3)))
        #expect(first.map(\.kind) == [.pushed])
        #expect(first.first?.stick == .right)
        #expect(reader.read(PadReading(time: 1.1, right: PadStick(x: 0, y: 1))).isEmpty)
        #expect(reader.read(PadReading(time: 1.2)).isEmpty)
        #expect(reader.read(PadReading(time: 1.3, right: PadStick(x: 1, y: 0))).map(\.kind) == [.pushed])
    }

    @Test func thePushIsEasedAndKeepsItsAngle() {
        var last = 0.0
        for length in stride(from: 0.0, through: 1.0, by: 0.01) {
            let stick = PadStick(x: length * cos(0.4), y: length * sin(0.4)).shaped(rest: 0.14, reach: 0.92, power: 1.6)
            #expect(stick.length >= last - 1e-12)
            #expect(stick.length <= 1 + 1e-12)
            if !stick.isResting { #expect(abs(atan2(stick.y, stick.x) - 0.4) < 1e-9) }
            last = stick.length
        }
        #expect(last == 1 || abs(last - 1) < 1e-9)
    }

    @Test func theLeftStickIsACrossThatDoesNotChatter() {
        var reader = PadReader()
        #expect(kinds(reader.read(PadReading(time: 0, left: PadStick(x: 0, y: -0.6)))) == [.moved(.down, step: 0)])
        #expect(reader.read(PadReading(time: 0.01, left: PadStick(x: 0, y: -0.45))).isEmpty)
        #expect(reader.read(PadReading(time: 0.02, left: PadStick(x: 0, y: -0.55))).isEmpty)
        #expect(reader.read(PadReading(time: 0.03, left: PadStick(x: 0.5, y: -0.45))).isEmpty)
        #expect(kinds(reader.read(PadReading(time: 0.04, left: PadStick(x: 0.8, y: -0.2)))) == [.moved(.right, step: 0)])
        #expect(kinds(reader.read(PadReading(time: 0.05, left: PadStick(x: -0.8, y: 0)))) == [.moved(.left, step: 0)])
        #expect(reader.read(PadReading(time: 0.06)).isEmpty)
        #expect(!reader.wantsTicks)
    }

    @Test func theCrossGoesBeforeTheStick() {
        var reader = PadReader()
        _ = reader.read(PadReading(time: 0, down: [.init(.up)]))
        #expect(reader.read(PadReading(time: 0.01, down: [.init(.up)], left: PadStick(x: 0, y: -1))).isEmpty)
        let events = reader.tick(at: 0.5)
        #expect(events.allSatisfy { if case .moved(.down, _) = $0.kind { false } else { true } })
    }

    @Test func aThumbRollingOverTheCrossGoesOnWithTheArmThatIsStillDown() {
        var reader = PadReader()
        _ = reader.read(PadReading(time: 0, down: PadButtons([.down])))
        _ = reader.read(PadReading(time: 0.1, down: PadButtons([.down, .right])))
        let back = reader.read(PadReading(time: 0.2, down: PadButtons([.down])))
        #expect(!back.contains { if case .moved = $0.kind { true } else { false } })
        let later = reader.tick(at: 0.2 + reader.feel.firstRepeat + 0.001)
        #expect(kinds(later).contains(.moved(.down, step: 1)))
        _ = reader.read(PadReading(time: 0.7))
        #expect(!reader.wantsTicks)
    }

    @Test func triggersAreButtonsWithTravel() {
        var reader = PadReader()
        #expect(reader.read(PadReading(time: 0, r2: 0.3)).isEmpty)
        #expect(reader.snapshot.r2 == 0.3)
        #expect(kinds(reader.read(PadReading(time: 0.1, r2: 0.6))) == [.pressed(.r2)])
        #expect(reader.read(PadReading(time: 0.15, r2: 0.36)).isEmpty)
        #expect(reader.snapshot.isDown(.r2))
        #expect(kinds(reader.read(PadReading(time: 0.2, r2: 0.1))).first == .tapped(.r2))
        #expect(!reader.snapshot.isDown(.r2))
    }

    @Test func everythingIsLetGoOfAndNothingIsPressedByIt() {
        var reader = PadReader()
        _ = reader.read(PadReading(time: 0, down: PadButtons([.a, .l1, .down]), r2: 1, left: PadStick(x: 1, y: 0)))
        let events = reader.letGo(at: 0.1)
        #expect(events.count == 4)
        #expect(events.allSatisfy { $0.isCut })
        #expect(!events.contains { if case .tapped = $0.kind { true } else { false } })
        #expect(reader.snapshot.isResting)
        #expect(!reader.wantsTicks)
        #expect(reader.tick(at: 9).isEmpty)
        #expect(reader.letGo(at: 10).isEmpty)
    }

    @Test func whatWasDownBeforeCountsOnceItHasBeenUp() {
        var reader = PadReader()
        reader.overlook(PadReading(time: 0, down: PadButtons([.a]), l2: 1, left: PadStick(x: 0, y: 1)))
        #expect(reader.read(PadReading(time: 0.1, down: PadButtons([.a, .b]), l2: 1, left: PadStick(x: 0, y: 1))).map(\.kind) == [.pressed(.b)])
        #expect(!reader.snapshot.isDown(.a))
        _ = reader.read(PadReading(time: 0.2))
        let events = kinds(reader.read(PadReading(time: 0.3, down: PadButtons([.a]), l2: 1, left: PadStick(x: 0, y: 1))))
        #expect(events == [.pressed(.a), .pressed(.l2), .moved(.up, step: 0)])
    }

    @Test func everyPressIsReleasedWhateverHappens() {
        var random = PadDice(seed: 7)
        var reader = PadReader()
        var down: [PadButton: Int] = [:]
        var time = 0.0
        func count(_ events: [PadEvent]) {
            for event in events {
                switch event.kind {
                case .pressed(let button): down[button, default: 0] += 1
                case .released(let button, _): down[button, default: 0] -= 1
                default: break
                }
            }
            #expect(down.values.allSatisfy { $0 == 0 || $0 == 1 })
        }
        for _ in 0..<4000 {
            time += random.next(in: 0.001...0.2)
            switch Int(random.next(in: 0...12)) {
            case 0: count(reader.letGo(at: time))
            case 1...3: count(reader.tick(at: time))
            default:
                let buttons = PadButton.allCases.filter { _ in random.next(in: 0...1) > 0.8 }
                count(
                    reader.read(
                        PadReading(
                            time: time, down: PadButtons(buttons.filter { $0 != .l2 && $0 != .r2 }), l2: random.next(in: 0...1),
                            r2: random.next(in: 0...1), left: PadStick(x: random.next(in: -1...1), y: random.next(in: -1...1)))))
            }
        }
        count(reader.letGo(at: time))
        #expect(down.values.allSatisfy { $0 == 0 })
    }
}

/// Numbers that look thrown and are the same every time.
struct PadDice {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }

    mutating func next(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + Double(next() % 1_000_003) / 1_000_002 * (range.upperBound - range.lowerBound)
    }

    mutating func whole(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(next() % UInt64(range.count)) }
}
