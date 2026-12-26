import Foundation
import Testing

@testable import TailscodeCore

/// A pull held by reference, which an expectation can move.
private final class Finger {
    private var pull: StudioDrawerPull
    var rest: StudioDrawer.Rest { pull.rest }

    init(_ drawer: StudioDrawer, resting rest: StudioDrawer.Rest, height: Double) {
        pull = StudioDrawerPull(drawer, resting: rest, height: height)
    }

    func move(to height: Double) -> Bool { pull.move(to: height) }

    func released(velocity: Double) -> StudioDrawer.Rest { pull.released(velocity: velocity) }
}

struct StudioDrawerTests {
    private let drawer = StudioDrawer(row: 80, gallery: 620)

    @Test func aPullDecidesOnlyOnceItCrossesTheThreshold() {
        let pull = Finger(drawer, resting: .row, height: 80)
        #expect(!pull.move(to: 80 + StudioDrawer.threshold - 1))
        #expect(pull.released(velocity: 0) == .row)
        #expect(pull.move(to: 80 + StudioDrawer.threshold))
        #expect(pull.released(velocity: 0) == .gallery)
        #expect(!pull.move(to: 400))
    }

    @Test func aPullDownClosesPastTheSameThreshold() {
        let pull = Finger(drawer, resting: .gallery, height: 620)
        #expect(!pull.move(to: 620 - StudioDrawer.threshold + 1))
        #expect(pull.released(velocity: 0) == .gallery)
        #expect(pull.move(to: 620 - StudioDrawer.threshold))
        #expect(pull.released(velocity: 0) == .row)
    }

    @Test func comingBackChangesItsMind() {
        let pull = Finger(drawer, resting: .row, height: 80)
        #expect(pull.move(to: 200))
        #expect(pull.move(to: 100))
        #expect(pull.rest == .row)
        #expect(pull.move(to: 330))
        #expect(!pull.move(to: 300))
        #expect(pull.move(to: 330 - StudioDrawer.threshold))
        #expect(pull.rest == .row)
    }

    @Test func aFlickFinishesFromAnywhere() {
        let pull = Finger(drawer, resting: .row, height: 80)
        _ = pull.move(to: 96)
        #expect(pull.released(velocity: StudioDrawer.flick) == .gallery)
        _ = pull.move(to: 500)
        #expect(pull.released(velocity: -StudioDrawer.flick) == .row)
    }

    @Test func aDrawerCaughtInTheMiddleGoesOnUnlessItIsMoved() {
        let pull = Finger(drawer, resting: .gallery, height: 300)
        #expect(!pull.move(to: 298))
        #expect(pull.released(velocity: 0) == .gallery)
    }

    @Test func pastAnEndItGivesLessAndNeverMoreThanItsSlack() {
        #expect(drawer.shown(300) == 300)
        var before = drawer.shown(620)
        for pulled in stride(from: 640.0, through: 4000, by: 20) {
            let shown = drawer.shown(pulled)
            #expect(shown > before && shown < 620 + 90)
            before = shown
        }
        #expect(drawer.shown(-2000) > 80 - 18)
        #expect(drawer.openness(drawer.shown(5000)) == 1)
        #expect(!StudioDrawer(row: 80, gallery: 200).opens)
    }

    @Test func theSpringTakesTheSamePathAtAnyFrameRate() {
        for velocity in [-3000.0, 0, 2400] {
            var fast = StudioSpring(from: 200, to: 620, velocity: velocity)
            var slow = fast
            for _ in 0..<24 { fast.advance(by: 1.0 / 120) }
            for _ in 0..<6 { slow.advance(by: 1.0 / 30) }
            #expect(abs(fast.value - slow.value) < 0.001)
            #expect(abs(fast.velocity - slow.velocity) < 0.01)
            for _ in 0..<120 { fast.advance(by: 1.0 / 120) }
            #expect(fast.isSettled(within: 0.4))
        }
    }
}

struct StudioTilesTests {
    private let row = StudioTiles(.row(side: 64), width: 402, gap: 8, margin: 12)
    private let gallery = StudioTiles(.columns(4), width: 402, gap: 4, margin: 12, bottom: 30)

    @Test func theTilesInSightAreExactlyTheOnesThatOverlapIt() {
        for tiles in [row, gallery, StudioTiles(.columns(3), width: 402, gap: 4, margin: 12, bottom: 30)] {
            for offset in stride(from: -40.0, through: 2200, by: 7) {
                let found = tiles.indexes(from: offset, length: 300, count: 90)
                let wanted = (0..<90).filter {
                    let start = tiles.isRow ? tiles.tile($0).x : tiles.tile($0).y
                    return start < offset + 300 && start + tiles.side > offset
                }
                #expect(wanted.allSatisfy(found.contains))
                #expect(found.count <= wanted.count + (tiles.isRow ? 1 : 4))
            }
        }
    }

    @Test func columnsFillTheWidthAndNothingRunsOver() {
        for count in StudioDensity.range {
            let tiles = StudioTiles(.columns(count), width: 402, gap: 4, margin: 12)
            #expect(tiles.tile(count - 1).x + tiles.side <= 390)
            #expect(tiles.tile(count - 1).x + tiles.side > 390 - Double(count))
            #expect(tiles.tile(count).x == 12)
        }
        #expect(gallery.length(of: 9) == gallery.tile(8).y + gallery.side + 30)
    }

    @Test func anOpeningShelfBeginsAsTheRowAndEndsAsTheGallery() {
        let from = StudioTileBlend.Pose(row, offset: 500, room: 402)
        let to = StudioTileBlend.Pose(gallery, offset: 95, room: 500)
        var blend = StudioTileBlend(from: from, to: to, progress: 0)
        for index in blend.indexes(of: 90) {
            let tile = blend.tile(index, of: 90)
            guard row.indexes(from: 500, length: 402, count: 90).contains(index) else {
                #expect(tile.alpha == 0)
                continue
            }
            #expect(tile.x == row.tile(index).x - 500 && tile.y == 1 && tile.side == 64)
        }
        blend.progress = 1
        for index in blend.indexes(of: 90) {
            let tile = blend.tile(index, of: 90)
            let end = gallery.tile(index)
            #expect(abs(tile.x - end.x) < 1e-9 && abs(tile.y - (end.y - 95)) < 1e-9)
            #expect(tile.side == end.side && tile.alpha == 1)
        }
    }

    @Test func theSameTilesGoBackTheWayTheyCame() {
        let from = StudioTileBlend.Pose(row, offset: 500, room: 402)
        let to = StudioTileBlend.Pose(gallery, offset: 95, room: 500)
        for share in stride(from: 0.0, through: 1, by: 0.1) {
            let up = StudioTileBlend(from: from, to: to, progress: share)
            let down = StudioTileBlend(from: to, to: from, progress: 1 - share)
            #expect(up.indexes(of: 90) == down.indexes(of: 90))
            for index in up.indexes(of: 90) {
                let (one, other) = (up.tile(index, of: 90), down.tile(index, of: 90))
                #expect(abs(one.x - other.x) < 1e-6 && abs(one.alpha - other.alpha) < 1e-6)
            }
        }
    }

    @Test func aTileIsHeldWhereItWasAskedForUnlessAnEndIsInTheWay() {
        let offset = gallery.offset(holding: 40, at: 250, room: 500, count: 90)
        let tile = gallery.tile(40)
        #expect(abs(tile.y + tile.side / 2 - offset - 250) < 1e-9)
        #expect(gallery.offset(holding: 1, at: 250, room: 500, count: 90) == 0)
        #expect(gallery.offset(holding: 89, at: 0, room: 500, count: 90) == gallery.length(of: 90) - 500)
        #expect(row.offset(holding: 2, at: 200, room: 402, count: 3) == 0)
    }

    @Test func twoFingersGoOneColumnAtATimeAndStopAtTheEnds() throws {
        #expect(StudioDensity.usual(in: 402) == 4)
        let out = try #require(StudioDensity.pinch(4.0 / 3, from: 4))
        #expect(out.columns == 3 && abs(out.progress - 1) < 1e-9)
        let closer = try #require(StudioDensity.pinch(0.9, from: 4))
        #expect(closer.columns == 5 && closer.progress > 0 && closer.progress < 1)
        #expect(StudioDensity.pinch(2, from: StudioDensity.range.lowerBound) == nil)
        #expect(StudioDensity.pinch(0.5, from: StudioDensity.range.upperBound) == nil)
        for width in [320.0, 402, 834, 959] {
            for columns in StudioDensity.range {
                let choice = StudioDensity.choice(of: columns, in: width)
                #expect(StudioDensity.columns(in: width, choice: choice) == columns)
            }
        }
    }
}
