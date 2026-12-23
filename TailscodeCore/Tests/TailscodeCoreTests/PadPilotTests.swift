import Foundation
import Testing

@testable import TailscodeCore

@Suite("What a press means where the person is")
struct PadPilotTests {
    /// Plays a line on a pad and gives back every order, with the scene staying what it is.
    private func fly(_ line: String, in scene: PadScene, map: PadMap = .standard) throws -> [PadOrder] {
        try fly(line, map: map) { _ in scene }
    }

    private func fly(_ line: String, map: PadMap = .standard, _ scene: ([PadOrder]) -> PadScene) throws -> [PadOrder] {
        var reader = PadReader(), pilot = PadPilot(map: map), orders: [PadOrder] = []
        let script = try PadScript.parse(line).get()
        var last: PadReading?
        for frame in 0...Int((script.lasts + 0.2) * 120) {
            let time = Double(frame) / 120
            var reading = script.reading(at: time, clock: time)
            let events: [PadEvent]
            if let old = last, { reading.time = old.time; return reading == old }() {
                events = reader.tick(at: time)
            } else {
                reading.time = time
                events = reader.read(reading)
            }
            reading.time = time
            last = reading
            for event in events { orders += pilot.take(event, in: scene(orders)) }
            orders += pilot.tick(at: time)
        }
        return orders
    }

    private let everything = Set(PadAction.allCases)

    @Test func aPressIsAtOnceWhereNothingElseIsMeantByHolding() throws {
        var pilot = PadPilot()
        let scene = PadScene(.list, ground: .plain, can: [.back])
        #expect(pilot.take(PadEvent(.pressed(.a), time: 0, down: PadButtons([.a])), in: scene) == [.run(.press)])
        #expect(pilot.take(PadEvent(.pressed(.b), time: 1, down: PadButtons([.b])), in: scene) == [.run(.back)])
    }

    @Test func aPressWaitsWhereHoldingOpensAMenu() throws {
        let scene = PadScene(.list, ground: .plain, can: [.itemMenu])
        #expect(try fly("a", in: scene) == [.run(.press)])
        #expect(try fly("hold:a:0.8", in: scene) == [.run(.itemMenu)])
        #expect(try fly("x", in: scene) == [.run(.itemMenu)])
    }

    @Test func nothingIsPressedWhereTheRingStandsOnNothing() throws {
        #expect(try fly("a", in: PadScene(.list, can: everything.subtracting([.itemMenu]))) == [])
    }

    @Test func anApprovalHasToBeHeldAllTheWay() throws {
        let scene = PadScene(.asking, ground: .held, can: [.deny, .back])
        #expect(try fly("a", in: scene) == [.begin(.press), .end(.press, isCut: false), .tooShort(.press)])
        #expect(try fly("hold:a:0.7", in: scene) == [.begin(.press), .end(.press, isCut: false), .tooShort(.press)])
        #expect(try fly("hold:a:1", in: scene) == [.begin(.press), .run(.press)])
        #expect(try fly("x", in: scene) == [.run(.deny)])
    }

    @Test func movingAwayLetsGoOfAnApproval() throws {
        let scene = PadScene(.asking, ground: .held)
        var pilot = PadPilot()
        _ = pilot.take(PadEvent(.pressed(.a), time: 0, down: PadButtons([.a])), in: scene)
        #expect(pilot.grip?.share(at: PadPilot.approval / 2) == 0.5)
        let orders = pilot.take(PadEvent(.moved(.down, step: 0), time: 0.5, down: PadButtons([.a, .down])), in: scene)
        #expect(orders == [.end(.press, isCut: true), .move(.down, step: 0)])
        #expect(pilot.tick(at: 5) == [])
    }

    @Test func anApprovalIsNeverMadeByAPadThatLeaves() {
        let scene = PadScene(.asking, ground: .held)
        var pilot = PadPilot(), reader = PadReader()
        for event in reader.read(PadReading(time: 0, down: PadButtons([.a]))) { _ = pilot.take(event, in: scene) }
        var orders: [PadOrder] = []
        for event in reader.letGo(at: 0.79) { orders += pilot.take(event, in: scene) }
        #expect(orders == [.end(.press, isCut: true)])
        #expect(pilot.tick(at: 2) == [])
    }

    @Test func aControlThatCountsItselfIsHeldForAsLongAsTheButton() throws {
        let scene = PadScene(.colosseum, ground: .holdsItself)
        #expect(try fly("hold:a:1.5", in: scene) == [.begin(.press), .end(.press, isCut: false)])
    }

    @Test func talkingLastsAsLongAsTheButton() throws {
        let scene = PadScene(.chat, ground: .plain, can: [.talk, .write])
        #expect(try fly("hold:y:1.2", in: scene) == [.begin(.talk), .end(.talk, isCut: false)])
        #expect(try fly("y", in: scene) == [.run(.write)])
    }

    @Test func anotherButtonWhileTalkingEndsIt() throws {
        let scene = PadScene(.chat, ground: .plain, can: [.talk, .write, .back])
        var pilot = PadPilot(), reader = PadReader()
        var orders: [PadOrder] = []
        for event in reader.read(PadReading(time: 0, down: PadButtons([.y]))) + reader.tick(at: 0.5) {
            orders += pilot.take(event, in: scene)
        }
        for event in reader.read(PadReading(time: 0.6, down: PadButtons([.y, .b]))) { orders += pilot.take(event, in: scene) }
        #expect(orders == [.begin(.talk), .end(.talk, isCut: true), .run(.back)])
    }

    @Test func aHeldBStopsAndATappedOneGoesBack() throws {
        let scene = PadScene(.chat, ground: .plain, can: [.stop, .back])
        #expect(try fly("b", in: scene) == [.run(.back)])
        #expect(try fly("hold:b:0.7", in: scene) == [.run(.stop)])
        #expect(try fly("hold:b:0.7", in: PadScene(.chat, ground: .plain, can: [.back])) == [.run(.back)])
    }

    @Test func aPageButtonGoesOnWhileItIsDown() throws {
        let orders = try fly("r2:1:1", in: PadScene(.list, can: [.pageDown]))
        #expect(orders.count > 4)
        #expect(orders.allSatisfy { $0 == .run(.pageDown) })
    }

    @Test func aHeldShoulderGoesToTheOtherRoomOnce() throws {
        for room in ColosseumRoom.allCases {
            let scene = PadScene(PadArena.context(of: room), can: PadArena.can(in: room))
            #expect(try fly("hold:r1:1.5", in: scene) == [.run(.next)])
        }
        #expect(try fly("r2:1:0.1", in: PadScene(.raid, can: PadArena.can(in: .raid))) == [.run(.rally)])
        #expect(try fly("r2:1:0.1", in: PadScene(.colosseum, can: PadArena.can(in: .board))).isEmpty)
        #expect(try fly("r3", in: PadScene(.raid, can: PadArena.can(in: .raid))) == [.run(.resetView)])
    }

    @Test func aButtonThatOpenedSomethingSaysNothingInIt() throws {
        let orders = try fly("options") { orders in
            orders.isEmpty ? PadScene(.list, can: [.colosseum]) : PadScene(.colosseum, ground: .plain, can: [.colosseum, .back])
        }
        #expect(orders == [.run(.colosseum)])
        let held = try fly("hold:a:1.4") { orders in
            orders.isEmpty ? PadScene(.list, ground: .plain) : PadScene(.asking, ground: .held)
        }
        #expect(held == [.run(.press)])
    }

    @Test func aChordIsNeitherOfItsButtons() throws {
        let map = PadMap.build(overrides: ["search": ["l1+a"]])
        let scene = PadScene(.list, ground: .plain, can: [.search, .previous])
        #expect(try fly("l1+a", in: scene, map: map) == [.run(.search)])
        #expect(try fly("l1", in: scene, map: map) == [.run(.previous)])
        #expect(try fly("a", in: scene, map: map) == [.run(.press)])
    }

    @Test func aChordOnTheCrossDoesNotMoveTheRing() throws {
        let map = PadMap.build(overrides: ["search": ["l1+down"]])
        #expect(try fly("l1+down", in: PadScene(.list, can: [.search]), map: map) == [.run(.search)])
        #expect(try fly("down", in: PadScene(.list, can: [.search]), map: map) == [.move(.down, step: 0)])
    }

    @Test func whatWouldDoNothingIsNotDone() throws {
        for button in PadButton.allCases where button.direction == nil && button != .l2 && button != .r2 {
            #expect(try fly(button.rawValue, in: PadScene(.chat)) == [], "\(button)")
        }
    }

    @Test func theHintsNameOnlyWhatIsThereAndTheFirstMattersMost() {
        let scene = PadScene(.asking, ground: .held, can: [.deny, .write, .back, .colosseum], words: [.press: "Allow"])
        let hints = PadHint.line(for: scene, map: .standard)
        #expect(hints.map(\.action) == [.press, .deny, .back, .write, .colosseum])
        #expect(hints[0].words == "Allow")
        #expect(hints[0].isHeld)
        #expect(hints[1].presses == [PadPress(.x)])
        #expect(PadHint.line(for: PadScene(.list), map: .standard).isEmpty)
    }

    @Test func bothShouldersAreOneHint() {
        let hints = PadHint.line(for: PadScene(.chat, can: [.previous, .next]), map: .standard)
        #expect(hints.count == 1)
        #expect(hints[0].presses == [PadPress(.l1), PadPress(.r1)])
        #expect(PadHint.line(for: PadScene(.chat, can: [.next]), map: .standard).first?.presses == [PadPress(.r1)])
    }

    @Test func whatASceneHasTakenIsNotHinted() {
        let scene = PadScene(.colosseum, ground: .plain, can: [.back, .openChat, .colosseum])
        let hints = PadHint.line(for: scene, map: .standard, taken: PadButtons([.a, .y]))
        #expect(hints.map(\.action) == [.back])
        #expect(PadHint.all(for: scene, map: .standard, taken: PadButtons([.a, .b, .y])).count == 1)
    }

    @Test func aHintIsNeverMoreThanAskedFor() {
        for context in PadContext.allCases {
            let scene = PadScene(context, ground: .plain, can: everything)
            #expect(PadHint.line(for: scene, map: .standard, most: 4).count <= 4)
            #expect(!PadHint.all(for: scene, map: .standard).isEmpty)
        }
    }

    @Test func everyShippedPressDoesWhatTheTableSays() throws {
        for definition in PadRegistry.all {
            for context in definition.contexts {
                for spec in definition.defaults {
                    let press = try #require(PadPress.parse(spec)?.press)
                    let line = press.isHeld ? "hold:\(press.button.rawValue):0.7" : press.button.rawValue
                    let ground: PadScene.Ground = definition.action == .press ? .plain : .nothing
                    let orders = try fly(line, in: PadScene(context, ground: ground, can: [definition.action]))
                    let expected: PadOrder = definition.action.isHeldDown ? .begin(definition.action) : .run(definition.action)
                    #expect(orders.first == expected, "\(definition.id) in \(context) on \(spec)")
                }
            }
        }
    }
}
