import Foundation
import Testing

@testable import TailscodeCore

@Suite("What every button is for")
struct PadMapTests {
    @Test func pressesAreWrittenAndReadTheSameWay() throws {
        for spec in ["a", "hold+y", "l1+a", "l2+down", "p4"] {
            let read = try #require(PadPress.parse(spec))
            #expect(read.press.spec == spec)
            #expect(read.contexts == nil)
        }
        let kept = try #require(PadPress.parse(" Chat, asking : Hold+Y "))
        #expect(kept.press == PadPress(.y, isHeld: true))
        #expect(kept.contexts == [.chat, .asking])
    }

    @Test(arguments: ["", "+", "a+", "+a", "hold+", "l1+l1", "l1+a+b", "kitchen:a", "chat,kitchen:a", ":a", "z", "hold"])
    func whatMeansNothingIsNotRead(_ spec: String) {
        #expect(PadPress.parse(spec) == nil)
    }

    @Test func nothingShippedGetsInTheWayOfAnythingElse() {
        let map = PadMap.standard
        #expect(map.issues.isEmpty)
        for definition in PadRegistry.all {
            #expect(map.specs[definition.id] == definition.defaults, "\(definition.id)")
            #expect(!definition.contexts.isEmpty)
            for context in definition.contexts { #expect(!map.presses(for: definition.action, in: context).isEmpty, "\(definition.id)") }
        }
        #expect(Set(PadRegistry.all.map(\.id)).count == PadRegistry.all.count)
        #expect(Set(PadRegistry.all.map(\.action)) == Set(PadAction.allCases))
    }

    @Test func everyContextCanBePressedInAndLeft() {
        for context in PadContext.allCases {
            #expect(!PadMap.standard.presses(for: .back, in: context).isEmpty, "\(context)")
            #expect(!PadMap.standard.presses(for: .colosseum, in: context).isEmpty, "\(context)")
            if context != .terminal { #expect(!PadMap.standard.presses(for: .press, in: context).isEmpty, "\(context)") }
        }
    }

    @Test func nothingIsBoundToAButtonThatEveryPadLacksAlone() {
        for definition in PadRegistry.all where [.press, .back, .colosseum, .sidebar, .send, .deny, .write, .talk, .stop].contains(definition.action) {
            let reachable = definition.defaults.compactMap { PadPress.parse($0)?.press.button }.contains { PadIdentity.usual.has($0) }
            #expect(reachable, "\(definition.id)")
        }
    }

    @Test func whatAPersonChoseGoesBeforeWhatWasShipped() {
        let map = PadMap.build(overrides: ["search": ["y"]])
        #expect(map.issues.isEmpty)
        #expect(map.action(for: PadPress(.y), in: .list) == .search)
        #expect(map.action(for: PadPress(.y), in: .chat) == .search)
        #expect(map.specs["chat.new"] == [])
        #expect(map.specs["write"] == ["asking,terminal:y"])
        #expect(map.action(for: PadPress(.y), in: .asking) == .write)
    }

    @Test func twoChoicesForOneButtonAreSaidOnceAndTheFirstKeepsIt() {
        let map = PadMap.build(overrides: ["search": ["r3"], "newest": ["r3"]])
        #expect(map.issues.count == 1)
        #expect(map.action(for: PadPress(.r3), in: .chat) != nil)
        #expect(map.action(for: PadPress(.r3), in: .list) == .search)
    }

    @Test func aBadLineIsSaidAndTheRestStands() {
        let map = PadMap.build(overrides: ["back": ["b", "banana"]])
        #expect(map.issues.count == 1)
        #expect(map.action(for: PadPress(.b), in: .list) == .back)
    }

    @Test func theFileIsReadAndSaysWhatItDoesNotKnow() throws {
        let read = PadMapFile.parse(Data(#"{"_readme":[], "search":"share", "help":null, "newest":["r3","l1+r3"], "nope":"a", "write":3}"#.utf8))
        #expect(read.overrides == ["search": ["share"], "help": [], "newest": ["r3", "l1+r3"]])
        #expect(read.issues.count == 2)
        #expect(PadMapFile.parse(Data("[".utf8)).issues.count == 1)
    }

    @Test func aChangeIsWrittenAndADefaultIsNotPinned() throws {
        let first = try PadMapFile.applying(["search": .bind(["l3"]), "help": .bind([]), "newest": .bind(["r3", "l1+a"])], to: nil)
        let read = PadMapFile.parse(first)
        #expect(read.overrides == ["search": ["l3"], "help": [], "newest": ["r3", "l1+a"]])
        #expect(read.issues.isEmpty)
        let back = try PadMapFile.applying(["search": .restoreDefault], to: first)
        #expect(PadMapFile.parse(back).overrides["search"] == nil)
        #expect(PadMapFile.parse(back).overrides["help"] == [])
        #expect(throws: PadMapFile.Failure.self) { try PadMapFile.applying(["search": .bind(["a"])], to: Data("not json".utf8)) }
    }

    @Test func aButtonIsRecordedTappedHeldOrTogether() throws {
        func record(_ line: String) throws -> PadPress? {
            var reader = PadReader(), capture = PadCapture()
            let script = try PadScript.parse(line).get()
            var result: PadPress?
            for reading in script.readings() {
                for event in reader.read(reading) { result = result ?? capture.take(event) }
            }
            return result
        }
        #expect(try record("y") == PadPress(.y))
        #expect(try record("hold:y:0.8") == PadPress(.y, isHeld: true))
        #expect(try record("l1+a") == PadPress(.a, with: .l1))
        #expect(try record("r2") == PadPress(.r2))
    }

    @Test func aButtonIsTakenFromWhoeverHasItWhereTheTwoMeet() throws {
        let map = PadMap.standard
        let press = PadPress(.y)
        #expect(PadMapEditor.conflicts(press, for: "search", in: map).map(\.id) == ["chat.new", "write"])
        let changes = PadMapEditor.adding(press, to: "search", in: map)
        #expect(changes["chat.new"] == .bind([]))
        #expect(changes["write"] == .bind(["asking,terminal:y"]))
        #expect(changes["search"] == .bind(["share", "y"]))
        let data = try PadMapFile.applying(changes, to: nil)
        let read = PadMapFile.parse(data)
        let after = PadMap.build(overrides: read.overrides, said: read.issues)
        #expect(after.issues.isEmpty)
        #expect(after.action(for: press, in: .list) == .search)
        #expect(after.action(for: press, in: .terminal) == .write)
        #expect(PadMapEditor.isCustomized("search", in: after))
        #expect(!PadMapEditor.isCustomized("back", in: after))
    }

    @Test func theLastWayBackIsNotTaken() {
        #expect(PadMapEditor.removing("b", from: "back", in: .standard) == nil)
        #expect(PadMapEditor.removing("a", from: "press", in: .standard) == nil)
        #expect(PadMapEditor.removing("share", from: "search", in: .standard) == ["search": .bind([])])
        guard case .refused = PadMapEditor.offer(PadPress(.b), to: "search", in: .standard) else { return #expect(Bool(false)) }
        let changes = PadMapEditor.adding(PadPress(.p1), to: "back", in: .standard)
        let map = PadMapEditor.after(changes, in: .standard)
        guard case .taken(_, let losing, _) = PadMapEditor.offer(PadPress(.b), to: "search", in: map) else {
            return #expect(Bool(false))
        }
        #expect(losing.map(\.id) == ["back"])
    }

    @Test func theCrossKeepsMovingAndTalkingIsHeld() {
        guard case .refused = PadMapEditor.offer(PadPress(.down), to: "search", in: .standard) else { return #expect(Bool(false)) }
        guard case .free(PadPress(.down, with: .l1), _) = PadMapEditor.offer(PadPress(.down, with: .l1), to: "search", in: .standard)
        else { return #expect(Bool(false)) }
        guard case .free(PadPress(.x, isHeld: true), _) = PadMapEditor.offer(PadPress(.x), to: "talk", in: .standard)
        else { return #expect(Bool(false)) }
        guard case .refused = PadMapEditor.offer(PadPress(.x, with: .l1), to: "talk", in: .standard) else { return #expect(Bool(false)) }
    }

    @Test func whateverIsOfferedLeavesNoButtonWithTwoOwners() {
        var dice = PadDice(seed: 41)
        var map = PadMap.standard
        for _ in 0..<400 {
            let definition = PadRegistry.all[dice.whole(0...(PadRegistry.all.count - 1))]
            let button = PadButton.allCases[dice.whole(0...(PadButton.allCases.count - 1))]
            let press = dice.whole(0...3) == 0 && button != .l1 ? PadPress(button, with: .l1) : PadPress(button, isHeld: dice.whole(0...2) == 0)
            switch PadMapEditor.offer(press, to: definition.id, in: map) {
            case .refused: continue
            case .free(let given, let changes), .taken(let given, _, let changes):
                map = PadMapEditor.after(changes, in: map)
                #expect(map.issues.isEmpty, "\(map.issues)")
                for context in definition.contexts { #expect(map.action(for: given, in: context) == definition.action) }
            }
            for context in PadContext.allCases where context != .terminal { #expect(!map.presses(for: .press, in: context).isEmpty) }
            for context in PadContext.allCases { #expect(!map.presses(for: .back, in: context).isEmpty) }
        }
    }

    @Test func thePageHasEveryActionOnce() {
        let ids = PadMapEditor.sections().flatMap { $0.definitions.map(\.id) }
        #expect(Set(ids).count == ids.count)
        #expect(Set(ids) == Set(PadRegistry.all.map(\.id)))
    }

    @Test func recordsThePressThatWasMeant() {
        let hub = PadHub(), pad = PadScript.pad(.xbox)
        hub.arrive(pad)
        func play(_ line: String, _ recording: inout PadRecording, from start: TimeInterval) -> PadRecording.Step {
            guard case .success(let script) = PadScript.parse(line) else { return .lapsed }
            for reading in script.readings(from: start) { hub.feed(reading, from: pad.id) }
            return recording.step(in: .standard, at: start + 1)
        }
        var recording = PadRecording(for: "search", on: hub, at: 10)
        #expect(hub.taken.buttons == PadButtons(PadButton.allCases))
        #expect(play("p1", &recording, from: 10) == .offered(.taken(PadPress(.p1), from: [.init(id: "effort.more", title: PadRegistry.definition("effort.more")?.title ?? "")], ["search": .bind(["p1"]), "effort.more": .bind(["writing:p1"])])))
        #expect(play("b", &recording, from: 12) == .refused(Localized.text("“%@” needs that button. Give it another one first.", PadRegistry.definition("back")?.title ?? "")))
        guard case .waiting(nil, let left) = recording.step(in: .standard, at: 15) else { return #expect(Bool(false)) }
        #expect(left > 0 && left < 1)
        #expect(recording.step(in: .standard, at: 40) == .lapsed)
    }

    @Test func aChoiceReplacesWhatWasThereUnlessItIsAskedToKeepIt() {
        #expect(PadMapEditor.offer(PadPress(.share), to: "menu", in: .standard, keeps: true) == .taken(PadPress(.share), from: [.init(id: "search", title: Localized.text("Search"))], ["menu": .bind(["x", "hold+a", "share"]), "search": .bind([])]))
        guard case .taken(_, _, let changes) = PadMapEditor.offer(PadPress(.share), to: "menu", in: .standard, keeps: false) else { return #expect(Bool(false)) }
        #expect(changes["menu"] == .bind(["share"]))
    }
}
