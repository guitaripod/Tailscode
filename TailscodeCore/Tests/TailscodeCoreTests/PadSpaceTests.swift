import Foundation
import Testing

@testable import TailscodeCore

@Suite("Where the ring goes next")
struct PadSpaceTests {
    private func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> SplitRect {
        SplitRect(x: x, y: y, width: width, height: height)
    }

    private func space(_ frames: [SplitRect]) -> PadSpace { PadSpace(spots: frames.map { PadSpot(frame: $0) }) }

    @Test func aRowThatIsDrawnAnewKeepsTheRingFromTheBoxBesideIt() {
        let row = rect(22, 190, 272, 60), box = rect(0, 210, 22, 21)
        var focus = PadFocus<String>()
        focus.stand(on: 0, ["row", "box"], space([row, box]))
        #expect(focus.follow(["box", "the row again", "one further"], in: space([box, row, rect(22, 250, 272, 60)])) == 1)
        #expect(focus.name == "the row again")
    }

    @Test func aPageThatIsPushedOnKeepsTheRing() {
        let page = PadArea(frame: rect(0, 0, 400, 800), room: [.up, .down])
        func look(_ rows: [Double]) -> PadSpace {
            PadSpace(spots: [PadSpot(frame: rect(150, 60, 60, 40))] + rows.map { PadSpot(frame: rect(0, $0, 400, 60), area: 0) }, areas: [page])
        }
        var focus = PadFocus<String>()
        focus.stand(on: 1, ["bar", "one", "two"], look([120, 180]))
        #expect(focus.follow(["bar", "nine", "ten"], in: look([240, 300])) == 1)
    }

    @Test func aListGoesRowByRowAndRoundAtItsEnds() {
        let list = space((0..<5).map { rect(0, Double($0) * 60, 320, 56) })
        for row in 0..<4 {
            #expect(list.step(.down, from: row) == .spot(row + 1))
            #expect(list.step(.up, from: row + 1) == .spot(row))
        }
        #expect(list.step(.down, from: 4) == .spot(0))
        #expect(list.step(.up, from: 0) == .spot(4))
        #expect(list.step(.down, from: 4, isFresh: false) == .nowhere)
        #expect(list.step(.up, from: 0, isFresh: false) == .nowhere)
    }

    @Test func aGridKeepsItsColumnsAndGoesOnToTheNextLine() {
        let grid = space((0..<12).map { rect(Double($0 % 4) * 100, Double($0 / 4) * 100, 90, 90) })
        #expect(grid.step(.down, from: 1) == .spot(5))
        #expect(grid.step(.up, from: 9) == .spot(5))
        #expect(grid.step(.right, from: 5) == .spot(6))
        #expect(grid.step(.left, from: 6) == .spot(5))
        #expect(grid.step(.right, from: 3) == .spot(4))
        #expect(grid.step(.left, from: 4) == .spot(3))
    }

    @Test func aBarOverAListIsReachedAndLeft() {
        let frames = [rect(8, 8, 36, 36), rect(276, 8, 36, 36)] + (0..<4).map { rect(0, 60 + Double($0) * 60, 320, 56) }
        let page = space(frames)
        #expect(page.step(.up, from: 2, eye: (30, 88)) == .spot(0))
        #expect(page.step(.up, from: 2, eye: (300, 88)) == .spot(1))
        #expect(page.step(.down, from: 0) == .spot(2))
        #expect(page.step(.down, from: 1) == .spot(2))
        #expect(page.step(.right, from: 0) == .spot(1))
    }

    @Test func aButtonInItsRowIsToTheSideOfItAndNotUnderIt() {
        let frames = [rect(0, 0, 320, 60), rect(270, 12, 36, 36), rect(0, 60, 320, 60), rect(270, 72, 36, 36)]
        let list = space(frames)
        #expect(list.step(.right, from: 0) == .spot(1))
        #expect(list.step(.left, from: 1) == .spot(0))
        #expect(list.step(.down, from: 0) == .spot(2))
        #expect(list.step(.down, from: 1) == .spot(3))
        #expect(list.step(.up, from: 2) == .spot(0))
    }

    @Test func panesBesideEachOtherAreCrossed() {
        let left = (0..<6).map { rect(0, Double($0) * 50, 300, 46) }
        let right = (0..<6).map { rect(320, Double($0) * 50, 600, 46) }
        let panes = space(left + right)
        #expect(panes.step(.right, from: 2) == .spot(8))
        #expect(panes.step(.left, from: 8) == .spot(2))
        #expect(panes.step(.down, from: 5) == .spot(0))
        #expect(panes.step(.up, from: 6) == .spot(11))
    }

    @Test func aRowThatIsCutIsScrolledToFirst() {
        let area = PadArea(frame: rect(0, 0, 320, 200), room: [.down])
        let rows = (0..<4).map { PadSpot(frame: rect(0, Double($0) * 60, 320, 56), area: 0) }
        let list = PadSpace(spots: rows, areas: [area])
        #expect(list.step(.down, from: 1) == .spot(2))
        #expect(list.step(.down, from: 3) == .scroll(0))
        #expect(list.step(.up, from: 0) != .scroll(0))
    }

    @Test func aLongAnswerIsScrolledThroughBeforeWhatComesAfterIt() {
        let area = PadArea(frame: rect(0, 100, 400, 600), room: [.up, .down])
        let long = PadSpot(frame: rect(0, 120, 400, 1400), area: 0)
        let after = PadSpot(frame: rect(0, 1530, 400, 40), area: 0)
        let bar = PadSpot(frame: rect(0, 720, 400, 50))
        let page = PadSpace(spots: [long, after, bar], areas: [area])
        #expect(page.step(.down, from: 0) == .scroll(0))
        let ended = PadSpace(spots: [long, after, bar], areas: [PadArea(frame: area.frame, room: [.up])])
        #expect(ended.step(.down, from: 2) != .scroll(0))
    }

    @Test func aGapTooWideForOneMoveIsScrolled() {
        let area = PadArea(frame: rect(0, 0, 400, 600), room: [.down])
        let page = PadSpace(
            spots: [PadSpot(frame: rect(0, 40, 400, 40), area: 0), PadSpot(frame: rect(0, 560, 400, 40), area: 0)], areas: [area])
        #expect(page.step(.down, from: 0) == .scroll(0))
    }

    @Test func aLineOfCardsIsLeftDownItsPage() {
        let page = PadArea(frame: rect(0, 0, 400, 600), room: [.down])
        let line = PadArea(frame: rect(0, 500, 400, 90), room: [.right], within: 0)
        let cards = [PadSpot(frame: rect(10, 505, 180, 80), area: 1), PadSpot(frame: rect(200, 505, 190, 80), area: 1)]
        let above = PadSpot(frame: rect(0, 400, 400, 60), area: 0)
        let space = PadSpace(spots: cards + [above], areas: [page, line])
        #expect(space.step(.down, from: 0) == .scroll(0))
        #expect(space.step(.right, from: 0) == .spot(1))
        #expect(space.step(.right, from: 1) == .scroll(1))
        #expect(space.step(.up, from: 0) == .spot(2))
        let below = PadSpot(frame: rect(0, 595, 400, 60), area: 0)
        #expect(PadSpace(spots: cards + [above, below], areas: [page, line]).step(.down, from: 1) == .spot(3))
    }

    @Test func nothingThereAndNothingToStandOn() {
        #expect(space([]).step(.down, from: 0) == .nowhere)
        #expect(space([]).first() == nil)
        #expect(space([rect(0, 0, 10, 10)]).step(.down, from: 0) == .nowhere)
        #expect(space([rect(0, 0, 10, 10)]).step(.down, from: 7) == .spot(0))
    }

    @Test func theNearestThingToAPlace() {
        let page = space([rect(0, 0, 100, 40), rect(0, 100, 100, 40), rect(200, 100, 100, 40)])
        #expect(page.first(near: (210, 90)) == 2)
        #expect(page.first() == 0)
    }

    @Test func partsOfAPage() {
        #expect(PadSpace.part(.down, from: 100, heads: [0, 100, 300, 500]) == 300)
        #expect(PadSpace.part(.up, from: 100, heads: [0, 100, 300, 500]) == 0)
        #expect(PadSpace.part(.down, from: 500, heads: [0, 100, 300, 500]) == nil)
    }

    @Test(arguments: 1...60) func everythingCanBeGotToFromEverywhere(_ seed: Int) {
        var dice = PadDice(seed: UInt64(seed))
        let frames = Self.page(&dice)
        let page = space(frames)
        for start in [0, frames.count / 2, frames.count - 1] {
            var found: Set<Int> = [start], edge = [start]
            while let here = edge.popLast() {
                for way in PadDirection.allCases {
                    if case .spot(let next) = page.step(way, from: here), found.insert(next).inserted { edge.append(next) }
                }
            }
            #expect(found.count == frames.count, "seed \(seed) from \(start) of \(frames.count)")
        }
        for here in frames.indices {
            #expect(PadDirection.allCases.contains { page.step($0, from: here) != .nowhere } || frames.count == 1)
        }
    }

    /// A page nobody would lay out on purpose: rows, grids, bars and panes, some over others, some inside.
    private static func page(_ dice: inout PadDice) -> [SplitRect] {
        var frames: [SplitRect] = []
        for _ in 0..<dice.whole(1...4) {
            let x = dice.next(in: 0...600), y = dice.next(in: 0...600)
            switch dice.whole(0...3) {
            case 0:
                for row in 0..<dice.whole(1...9) {
                    frames.append(SplitRect(x: x, y: y + Double(row) * 52, width: 300, height: 50))
                    if dice.whole(0...2) == 0 { frames.append(SplitRect(x: x + 250, y: y + Double(row) * 52 + 8, width: 34, height: 34)) }
                }
            case 1:
                let columns = dice.whole(1...5)
                for cell in 0..<dice.whole(1...14) {
                    frames.append(SplitRect(x: x + Double(cell % columns) * 90, y: y + Double(cell / columns) * 90, width: 80, height: 80))
                }
            case 2:
                for item in 0..<dice.whole(1...8) {
                    frames.append(SplitRect(x: x + Double(item) * 44, y: y, width: 40, height: dice.next(in: 20...60)))
                }
            default:
                for _ in 0..<dice.whole(1...6) {
                    frames.append(
                        SplitRect(
                            x: dice.next(in: 0...900), y: dice.next(in: 0...900), width: dice.next(in: 10...400),
                            height: dice.next(in: 10...200)))
                }
            }
        }
        return frames
    }

    @Test func aFullPageIsReckonedInAFrame() {
        let frames = (0..<300).map { rect(Double($0 % 6) * 60, Double($0 / 6) * 44, 56, 40) }
        let began = PadClock.now
        let page = space(frames)
        _ = page.step(.down, from: 10)
        let took = PadClock.now - began
        #expect(took < 2, "\(took) s in a debug build")
    }
}

@Suite("What the ring stands on")
struct PadFocusTests {
    private func rows(_ names: [String], from y: Double = 0) -> (names: [String], space: PadSpace) {
        (names, PadSpace(spots: names.indices.map { PadSpot(frame: SplitRect(x: 0, y: y + Double($0) * 60, width: 300, height: 56)) }))
    }

    @Test func itStaysOnItsRowWhileTheListMovesUnderIt() {
        var focus = PadFocus<String>()
        let before = rows(["a", "b", "c"])
        #expect(focus.move(.down, among: before.names, in: before.space) == .to(0))
        #expect(focus.move(.down, among: before.names, in: before.space) == .to(1))
        let after = rows(["new", "a", "b", "c"])
        #expect(focus.follow(after.names, in: after.space) == 2)
        #expect(focus.name == "b")
        #expect(focus.frame?.y == 120)
    }

    @Test func whatHasGoneGivesTheRingToItsNeighbour() {
        var focus = PadFocus<String>()
        let before = rows(["a", "b", "c", "d"])
        focus.stand(on: 2, before.names, before.space)
        let after = rows(["a", "b", "d"])
        #expect(focus.follow(after.names, in: after.space) == 2)
        #expect(focus.name == "d")
        #expect(focus.follow([], in: PadSpace(spots: [])) == nil)
        #expect(focus.name == nil)
    }

    @Test func aPushBackGoesBackToWhereItCameFrom() {
        let names = ["left", "right", "wide"]
        let space = PadSpace(spots: [
            PadSpot(frame: SplitRect(x: 0, y: 0, width: 100, height: 40)), PadSpot(frame: SplitRect(x: 200, y: 0, width: 100, height: 40)),
            PadSpot(frame: SplitRect(x: 0, y: 60, width: 300, height: 40)),
        ])
        for start in [0, 1] {
            var focus = PadFocus<String>()
            focus.stand(on: start, names, space)
            #expect(focus.move(.down, among: names, in: space) == .to(2))
            #expect(focus.move(.up, among: names, in: space) == .to(start))
            #expect(focus.move(.down, among: names, in: space) == .to(2))
        }
    }

    @Test func theColumnIsKeptAcrossSomethingWide() {
        let names = ["a", "b", "wide", "c", "d"]
        let space = PadSpace(spots: [
            PadSpot(frame: SplitRect(x: 0, y: 0, width: 100, height: 40)), PadSpot(frame: SplitRect(x: 200, y: 0, width: 100, height: 40)),
            PadSpot(frame: SplitRect(x: 0, y: 50, width: 300, height: 40)), PadSpot(frame: SplitRect(x: 0, y: 100, width: 100, height: 40)),
            PadSpot(frame: SplitRect(x: 200, y: 100, width: 100, height: 40)),
        ])
        var focus = PadFocus<String>()
        focus.stand(on: 1, names, space)
        _ = focus.move(.down, among: names, in: space)
        #expect(focus.move(.down, among: names, in: space) == .to(4))
    }

    @Test func itBeginsWhereItIsAtHome() {
        var focus = PadFocus<String>()
        let list = rows(["a", "b", "c"])
        #expect(focus.move(.down, among: list.names, in: list.space, home: 2) == .to(2))
        focus.clear()
        #expect(focus.move(.up, among: list.names, in: list.space) == .to(0))
        #expect(focus.move(.up, among: [], in: PadSpace(spots: [])) == .nowhere)
    }
}
