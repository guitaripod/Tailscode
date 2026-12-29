import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Turning a 3D model") struct Model3DOrbitTests {
    private let camera = ModelView.Camera(from: SIMD3(3, 2, 5), at: SIMD3(0, 1, 0), up: SIMD3(0, 1, 0), angle: 40)

    private func orbit() -> Model3DOrbit { Model3DOrbit(camera: camera, size: SIMD3(2, 2, 2), middle: SIMD3(0, 1, 0)) }

    private func isNear(_ one: SIMD3<Double>, _ two: SIMD3<Double>, _ slack: Double = 1e-9) -> Bool {
        Model3DOrbit.length(one - two) < slack
    }

    @Test func itOpensWhereBlenderStood() {
        let orbit = orbit()
        #expect(isNear(orbit.eye, camera.from))
        #expect(isNear(orbit.target, camera.at))
        #expect(orbit.isHome)
        let ray = orbit.ray(across: 0.5, down: 0.5, shape: Model3DOrbit.frame)
        #expect(isNear(ray.along, (camera.at - camera.from) / Model3DOrbit.length(camera.at - camera.from)))
    }

    /// Whatever a hand does, the view stands somewhere real: its three directions stay square to each
    /// other, it never goes over the model's head, and home is one press away.
    @Test func anyRunOfTouchesLeavesAViewThatStands() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            var orbit = orbit()
            for _ in 0..<40 {
                let one = Double.random(in: -3...3, using: &random)
                let two = Double.random(in: -3...3, using: &random)
                switch Int.random(in: 0..<4, using: &random) {
                case 0: orbit.drag(across: one, down: two)
                case 1: orbit.zoom(by: exp(one))
                case 2: orbit.slide(across: one, down: two)
                default: orbit.drag(across: .nan, down: .infinity)
                }
                let away = (orbit.eye - orbit.target) / orbit.distance
                #expect(abs((orbit.right * orbit.up).sum()) < 1e-9)
                #expect(abs((orbit.right * away).sum()) < 1e-9)
                #expect(abs((orbit.up * away).sum()) < 1e-9)
                #expect(orbit.up.y > 0)
                #expect(orbit.eye.x.isFinite && orbit.eye.y.isFinite && orbit.eye.z.isFinite)
                #expect(orbit.distance >= orbit.reach * 0.02)
                #expect(orbit.depth.lowerBound > 0 && orbit.depth.contains(orbit.distance))
            }
            orbit.goHome()
            #expect(orbit == self.orbit())
        }
    }

    @Test func aDragToTheRightBringsTheLeftSideRound() {
        var orbit = orbit()
        let before = orbit.eye
        orbit.drag(across: 0.1, down: 0)
        #expect(((orbit.eye - before) * orbit.right).sum() < 0)
        #expect(abs(orbit.eye.y - before.y) < 1e-9)
        orbit.drag(across: 0, down: 0.1)
        #expect(orbit.eye.y > before.y)
    }

    @Test func aTallFrameLosesNothingTheStillShowed() {
        let orbit = orbit()
        #expect(orbit.angle(inFrame: 4.0 / 3) == orbit.angle)
        #expect(orbit.angle(inFrame: 2) == orbit.angle)
        let tall = orbit.angle(inFrame: 0.5)
        #expect(abs(tan(tall / 2) * 0.5 - tan(orbit.angle / 2) * Model3DOrbit.frame) < 1e-9)
    }

    @Test func theNextVersionIsSeenFromTheSameSide() {
        var left = orbit()
        left.drag(across: 0.3, down: 0.2)
        left.zoom(by: 2)
        let twice = ModelView.Camera(from: SIMD3(6, 4, 10), at: SIMD3(0, 2, 0), up: SIMD3(0, 1, 0), angle: 40)
        let next = Model3DOrbit(camera: twice, size: SIMD3(4, 4, 4), middle: SIMD3(0, 2, 0))
        let carried = next.carrying(left)
        #expect(carried.turn == left.turn && carried.lift == left.lift)
        #expect(abs(carried.distance / next.distance - 0.5) < 1e-9)
        #expect(next.carrying(orbit()) == next)
    }

    @Test func easingArrivesByTheShortWay() {
        var one = orbit()
        var two = orbit()
        one.drag(across: 0.9, down: 0)
        two.drag(across: -0.9, down: 0)
        #expect(one.towards(two, by: 1) == two)
        let half = one.towards(two, by: 0.5)
        #expect(abs((half.turn - one.turn).remainder(dividingBy: 2 * .pi)) < 0.2 * .pi)
    }

    @Test func aModelWithoutACameraIsSeenWhole() {
        let orbit = Model3DOrbit(camera: nil, size: SIMD3(10, 1, 1), middle: SIMD3(5, 0, 0))
        let seen = orbit.distance * sin(orbit.angle / 2)
        #expect(seen >= orbit.reach)
        #expect(Model3DOrbit(camera: nil, size: .zero, middle: nil).eye.x.isFinite)
        let inside = ModelView.Camera(from: .zero, at: .zero, up: SIMD3(0, 1, 0), angle: 40)
        #expect(Model3DOrbit(camera: inside, size: SIMD3(1, 1, 1), middle: .zero).distance > 0.5)
    }

    @Test func placesAreRememberedForVersionsAndForgottenPastTheirNumber() {
        let name = UUID().uuidString.filter(\.isLetter)
        func file(_ name: String) -> FileReference { FileReference(path: "/tmp/\(name).blend", mime: nil) }
        var left = orbit()
        left.drag(across: 0.3, down: 0)
        Model3DPlaces.keep(left, for: file(name))
        #expect(Model3DPlaces.start(orbit(), for: file(name + "-v2")) == left)
        Model3DPlaces.keep(orbit(), for: file(name))
        #expect(Model3DPlaces.start(orbit(), for: file(name)).isHome)
    }
}

@Suite("A hand on a 3D model") struct Model3DHandTests {
    private func hand() -> Model3DHand {
        Model3DHand(Model3DOrbit(camera: nil, size: SIMD3(1, 1, 1), middle: .zero))
    }

    private func settle(_ hand: inout Model3DHand, rate: Double = 120) -> Int {
        var frames = 0
        while hand.step(1 / rate), frames < 2000 { frames += 1 }
        return frames
    }

    @Test func aFingerIsFollowedExactly() {
        var hand = hand()
        var straight = hand.orbit
        for step in 0..<20 {
            hand.turn(across: 0.01, down: 0.004, at: Double(step) / 120)
            straight.drag(across: 0.01, down: 0.004)
            #expect(hand.orbit == straight)
        }
    }

    @Test func aFlickGlidesOnAndStopsAndAHandThatStoodStillDoesNot() {
        var flick = hand()
        for step in 0..<8 { flick.turn(across: 0.02, down: 0, at: Double(step) / 120) }
        let released = flick.orbit
        flick.letGo(at: 8.0 / 120)
        let frames = settle(&flick)
        #expect(frames > 20 && frames < 400)
        #expect(flick.orbit != released && !flick.isMoving)

        var still = hand()
        for step in 0..<8 { still.turn(across: 0.02, down: 0, at: Double(step) / 120) }
        let stood = still.orbit
        still.letGo(at: 1)
        _ = settle(&still)
        #expect(still.orbit == stood)
    }

    /// The same flick ends in the same place on a screen of any speed.
    @Test func aFlickGoesAsFarAtSixtyAsAtAHundredAndTwenty() {
        func end(_ rate: Double) -> Double {
            var hand = hand()
            for step in 0..<8 { hand.turn(across: 0.02, down: 0, at: Double(step) / 120) }
            hand.letGo(at: 8.0 / 120)
            _ = settle(&hand, rate: rate)
            return hand.orbit.turn
        }
        #expect(abs((end(60) - end(120)).remainder(dividingBy: 2 * .pi)) < 0.01)
    }

    @Test func aKeyAndTheWayHomeAreEasedAndACalmHandArrivesAtOnce() {
        var hand = hand()
        hand.nudge(across: 0.2, down: 0.1)
        #expect(hand.orbit != hand.goal && hand.isMoving)
        #expect(settle(&hand) < 200)
        #expect(hand.orbit == hand.goal)
        hand.goHome()
        _ = settle(&hand)
        #expect(hand.orbit.isHome)
        hand.isCalm = true
        hand.zoom(by: 2)
        #expect(hand.orbit == hand.goal && !hand.isMoving)
    }
}

@Suite("Finding the part under a finger") struct Model3DPartsTests {
    /// A square facing the z axis, of two triangles.
    private func square(_ z: Float, _ x: Float = 0) -> (points: [SIMD3<Float>], indices: [UInt32]) {
        ([SIMD3(x - 1, -1, z), SIMD3(x + 1, -1, z), SIMD3(x + 1, 1, z), SIMD3(x - 1, 1, z)], [0, 1, 2, 0, 2, 3])
    }

    private func ray(_ x: Double, _ y: Double = 0) -> Model3DRay {
        Model3DRay(from: SIMD3(x, y, 10), along: SIMD3(0, 0, -1))
    }

    @Test func theNearestSurfaceIsTheOneTouched() {
        var parts = Model3DParts()
        let (back, front, side) = (square(0), square(2), square(0, 5))
        parts.add("Back", points: back.points, indices: back.indices)
        parts.add("Front", points: front.points, indices: front.indices)
        parts.add("Side", points: side.points, indices: side.indices)
        #expect(parts.hit(ray(0.2)) == "Front")
        #expect(parts.hit(ray(5.2)) == "Side")
        #expect(parts.hit(ray(3)) == nil)
        #expect(parts.hit(Model3DRay(from: SIMD3(0.2, 0, -10), along: SIMD3(0, 0, 1))) == "Back")
        #expect(parts.hit(Model3DRay(from: SIMD3(0.2, 0, 1), along: SIMD3(0, 0, 1))) == "Front")
    }

    @Test func surfacesOfOneNameAreOnePartAndBrokenOnesAreLeftOut() {
        var parts = Model3DParts()
        parts.add("Lid", points: square(0).points, indices: square(0).indices)
        parts.add("Lid", points: square(0, 5).points, indices: square(0, 5).indices)
        parts.add("Broken", points: [SIMD3(0, 0, 0)], indices: [0, 1, 2, 7])
        parts.add("Empty", points: [], indices: [])
        #expect(parts.parts.map(\.name) == ["Lid"])
        #expect(parts.hit(ray(5)) == "Lid" && parts.hit(ray(0.1)) == "Lid")
        #expect(parts.parts[0].high.x == 6)
    }

    /// The boxes only save work: what they find is what asking every triangle finds.
    @Test func theBoxesNeverChangeTheAnswer() {
        var random = SystemRandomNumberGenerator()
        func point() -> SIMD3<Float> { SIMD3((0..<3).map { _ in Float.random(in: -4...4, using: &random) }) }
        var parts = Model3DParts()
        var singles: [Model3DParts] = []
        for part in 0..<12 {
            let points = (0..<600).map { _ in point() }
            let near = points.enumerated().map { index, spot in index % 3 == 0 ? spot : points[index - index % 3] + spot * 0.1 }
            parts.add("\(part)", points: near, indices: (0..<600).map(UInt32.init))
            for triangle in stride(from: 0, to: 600, by: 3) {
                var single = Model3DParts()
                single.add("\(part)", points: near, indices: [0, 1, 2].map { UInt32(triangle + $0) })
                singles.append(single)
            }
        }
        for _ in 0..<60 {
            let from = SIMD3<Double>(point()) * 3
            let aim = SIMD3<Double>(point()) - from
            let ray = Model3DRay(from: from, along: aim / Model3DOrbit.length(aim))
            let found = parts.hit(ray)
            #expect((found != nil) == singles.contains { $0.hit(ray) != nil })
            if let found { #expect(singles.contains { $0.hit(ray) == found }) }
        }
    }

    @Test func aModelOfAMillionTrianglesAnswersInsideAFrame() {
        var parts = Model3DParts()
        let side = 708
        var points: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for row in 0...side {
            for column in 0...side {
                let (x, y) = (Float(column) / Float(side) * 4 - 2, Float(row) / Float(side) * 4 - 2)
                points.append(SIMD3(x, y, sin(x * 3) * cos(y * 3) * 0.3))
            }
        }
        for row in 0..<side {
            for column in 0..<side {
                let at = UInt32(row * (side + 1) + column)
                let up = at + UInt32(side + 1)
                indices += [at, at + 1, up, at + 1, up + 1, up]
            }
        }
        parts.add("Hill", points: points, indices: indices)
        #expect(parts.hit(ray(0.31, 0.17)) == "Hill")
    }
}
