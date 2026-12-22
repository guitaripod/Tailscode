import Foundation
import Testing

@testable import TailscodeCore

@Suite("What a pad is called, looks like and feels like")
struct PadLookTests {
    @Test func aPadIsKnownByItsNameAndItsNumbers() {
        #expect(PadKind.read(name: "Xbox Wireless Controller") == .xbox)
        #expect(PadKind.read(name: "DualSense Wireless Controller") == .playStation)
        #expect(PadKind.read(name: "Wireless Controller", vendor: 0x054C) == .playStation)
        #expect(PadKind.read(name: "Pro Controller", vendor: 0x057E) == .nintendo)
        #expect(PadKind.read(name: "Razer Kishi V3 Pro", vendor: 0x045E) == .kishi)
        #expect(PadKind.read(name: "Steam Deck Controller", vendor: 0x28DE, product: 0x1205) == .steamDeck)
        #expect(PadKind.read(name: "Backbone One") == .generic)
    }

    @Test(arguments: PadKind.allCases) func everyLetterStandsSomewhereOnce(_ kind: PadKind) {
        let letters = PadPlace.allCases.map { kind.letter(at: $0) }
        #expect(Set(letters) == [.a, .b, .x, .y])
        for place in PadPlace.allCases { #expect(kind.place(of: kind.letter(at: place)) == place) }
        #expect(kind.place(of: .l1) == nil)
    }

    @Test func lettersAreReadByWhereTheyArePrinted() {
        let south = PadReading(time: 0, down: PadButtons([.a, .up]))
        #expect(south.lettered(for: .xbox, swaps: false).down == PadButtons([.a, .up]))
        #expect(south.lettered(for: .nintendo, swaps: false).down == PadButtons([.b, .up]))
        #expect(south.lettered(for: .xbox, swaps: true).down == PadButtons([.b, .up]))
        #expect(south.lettered(for: .nintendo, swaps: true).down == PadButtons([.a, .up]))
        let west = PadReading(time: 0, down: PadButtons([.x]))
        #expect(west.lettered(for: .nintendo, swaps: false).down == PadButtons([.y]))
        #expect(west.lettered(for: .xbox, swaps: true).down == PadButtons([.x]))
    }

    @Test(arguments: PadKind.allCases) func everyButtonHasANameAndAPicture(_ kind: PadKind) {
        for button in PadButton.allCases {
            #expect(!kind.name(of: button).isEmpty)
            let glyph = PadGlyph.of(button, on: kind)
            #expect(!glyph.text.isEmpty)
            #expect(!glyph.symbols.isEmpty)
        }
        let glyphs = [PadButton.a, .b, .x, .y].map { PadGlyph.of($0, on: kind) }
        #expect(Set(glyphs).count == 4)
    }

    @Test(arguments: PadKind.allCases) func thePictureHasEveryButtonInsideItself(_ kind: PadKind) {
        let picture = PadPicture.of(kind)
        let parts = picture.parts(for: kind)
        #expect(Set(parts.map(\.button)) == Set(PadButton.allCases))
        #expect(parts.count == PadButton.allCases.count)
        for part in parts {
            let frame = PadPicture.frame(of: part.shape)
            #expect(frame.x >= -1e-9 && frame.maxX <= 1 + 1e-9, "\(part.button)")
            #expect(frame.y >= -1e-9 && frame.maxY <= picture.height + 1e-9, "\(part.button)")
        }
        for (index, one) in parts.enumerated() {
            for other in parts[(index + 1)...] {
                let first = PadPicture.frame(of: one.shape), second = PadPicture.frame(of: other.shape)
                let across = min(first.maxX, second.maxX) - max(first.x, second.x)
                let down = min(first.maxY, second.maxY) - max(first.y, second.y)
                let touches = across > 0.002 && down > 0.002
                #expect(!touches || one.button.isFace && other.button.isFace, "\(one.button) over \(other.button) on \(kind)")
            }
        }
        for place in PadPlace.allCases {
            let letter = kind.letter(at: place)
            let frame = parts.first { $0.button == letter }.map { PadPicture.frame(of: $0.shape) }
            #expect(frame != nil)
        }
    }

    @Test func aRumbleStaysWithinTheMotorsAndEnds() {
        for pattern in PadRumble.allCases {
            #expect(pattern.lasts > 0 && pattern.lasts < 2)
            var isFelt = false
            for step in 0...400 {
                let force = pattern.force(at: Double(step) / 200)
                #expect((0...1).contains(force.deep) && (0...1).contains(force.sharp))
                if force.deep > 0 || force.sharp > 0 { isFelt = true }
            }
            #expect(isFelt)
            let after = pattern.force(at: pattern.lasts + 0.001)
            #expect(after.deep == 0 && after.sharp == 0)
        }
    }

    @Test func theStrongestOfTwoRumblesIsFelt() {
        var mix = PadRumbleMix()
        mix.play(.roar, strength: 1, at: 0)
        mix.play(.tick, strength: 1, at: 0.5)
        #expect(mix.force(at: 0.505).deep == PadRumble.roar.force(at: 0.505).deep)
        #expect(mix.isPlaying)
        _ = mix.force(at: 3)
        #expect(!mix.isPlaying)
        mix.play(.blow, strength: 0.5, at: 4)
        #expect(abs(mix.force(at: 4).sharp - PadRumble.blow.force(at: 0).sharp / 2) < 1e-9)
    }

    @Test func aPageRunsAsFastOnEveryDisplay() {
        func run(_ rate: Double) -> Double {
            var scroll = PadScroll()
            var gone = 0.0
            for frame in 0..<Int(rate * 1.5) {
                let stick = Double(frame) / rate < 1 ? PadStick(x: 0, y: -1) : .rest
                gone += scroll.step(stick, over: 1 / rate).y
            }
            #expect(!scroll.isMoving)
            return gone
        }
        let sixty = run(60), fast = run(120), faster = run(240)
        #expect(sixty > 2470 && sixty < 2730)
        #expect(abs(sixty - fast) < sixty * 0.01)
        #expect(abs(fast - faster) < fast * 0.01)
    }

    @Test func theRingArrivesWithoutPassingAndDoesNotCareForTheRate() {
        func arrive(_ rate: Double) -> [Double] {
            var ring = PadRingMotion(at: SplitRect(x: 0, y: 0, width: 100, height: 40), radius: 8)
            ring.aim(at: SplitRect(x: 0, y: 400, width: 300, height: 40), radius: 12)
            var places: [Double] = []
            while ring.isMoving, places.count < 4000 {
                ring.step(over: 1 / rate)
                places.append(ring.frame.y)
            }
            #expect(ring.frame.y == 400 && ring.frame.width == 300 && ring.radius == 12)
            return places
        }
        for rate in [60.0, 120, 144] {
            let places = arrive(rate)
            #expect(zip(places, places.dropFirst()).allSatisfy { $0 <= $1 + 1e-9 })
            #expect(places.allSatisfy { $0 <= 400 + 1e-9 })
            #expect(Double(places.count) / rate < 0.5)
            #expect(places[Int(rate / 8)] > 330)
        }
    }

    @Test func theRingGoesAlongWithWhatScrolls() {
        var ring = PadRingMotion(at: SplitRect(x: 0, y: 100, width: 100, height: 40), radius: 8)
        ring.carry(by: (0, -30))
        #expect(!ring.isMoving)
        #expect(ring.frame.y == 70)
    }

    @Test func theRingStaysOnTheSurfaceAndRoundThingsStayRound() {
        let screen = SplitRect(x: 0, y: 0, width: 390, height: 844)
        let edge = PadRingLook.around(SplitRect(x: 0, y: 0, width: 390, height: 60), radius: 0, in: screen)
        #expect(edge.frame.x > 0 && edge.frame.maxX < 390 && edge.frame.y > 0)
        let round = PadRingLook.around(SplitRect(x: 100, y: 100, width: 44, height: 44), radius: 22, in: screen)
        #expect(round.radius == round.frame.width / 2)
    }

    @Test func aScriptSaysWhatItMeansAndWhatItCannotRead() throws {
        let script = try PadScript.parse("down*2 wait:1 hold:a:1.2 l1+a ls:0.8:0:0.5 rs:0:-1:1 l2:0.7:1 shot:home").get()
        #expect(script.marks.map(\.name) == ["home"])
        #expect(script.marks[0].at == script.lasts)
        #expect(script.lasts > 5)
        for line in ["jump", "hold:a", "a*0", "a*x", "l1+", "ls:1:2", "wait"] {
            guard case .failure = PadScript.parse(line) else { return #expect(Bool(false), "\(line)") }
        }
        let down = try PadScript.parse("down").get()
        #expect(down.reading(at: 0.01, clock: 9).down == PadButtons([.down]))
        #expect(down.reading(at: 0.01, clock: 9).time == 9)
        #expect(down.reading(at: 0.1, clock: 9).down.isEmpty)
    }
}
