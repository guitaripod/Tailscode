import Foundation
import Testing

@testable import TailscodeCore

@Suite("The chrome steps aside while a short window is read")
struct ReadingRoomTests {
    private static let depth = 150.0

    private static func page(_ offset: Double, end: Double = 4000, top: Double = 0) -> ReadingRoom.Page {
        ReadingRoom.Page(offset: offset, fromEnd: end - offset, fromTop: offset - top)
    }

    private static func drag(
        _ room: inout ReadingRoom, from start: Double, to finish: Double, end: Double = 4000
    ) -> [ReadingRoom.Stance] {
        room.dragBegan(at: page(start, end: end))
        var changes: [ReadingRoom.Stance] = []
        let step = start < finish ? 4.0 : -4.0
        for offset in stride(from: start + step, through: finish, by: step) {
            if let change = room.scrolled(to: page(offset, end: end), byReader: true, depth: depth) {
                changes.append(change)
            }
        }
        return changes
    }

    @Test("A reading drag away from both ends sends the chrome aside once")
    func readingSendsItAside() {
        var room = ReadingRoom()
        #expect(Self.drag(&room, from: 3600, to: 3000) == [.aside])
        #expect(room.stance == .aside)
    }

    @Test("A nudge shorter than the travel leaves everything where it was")
    func aNudgeDoesNothing() {
        var room = ReadingRoom()
        #expect(Self.drag(&room, from: 2000, to: 1960).isEmpty)
        #expect(room.stance == .docked)
    }

    @Test("Reading forward through the history steps aside as reading back does")
    func eitherDirectionReads() {
        var room = ReadingRoom()
        #expect(Self.drag(&room, from: 1000, to: 1200) == [.aside])
    }

    @Test("Nothing leaves while the end of the page is still in the box's room")
    func theEndKeepsTheBox() {
        var room = ReadingRoom()
        #expect(Self.drag(&room, from: 4000, to: 3880).isEmpty)
        #expect(Self.drag(&room, from: 3880, to: 3800) == [.aside])
    }

    @Test("The app's own scrolling never sends the chrome away")
    func programmaticMovesStay() {
        var room = ReadingRoom()
        for offset in stride(from: 3000.0, through: 1000, by: -50) {
            #expect(room.scrolled(to: Self.page(offset), byReader: false, depth: Self.depth) == nil)
        }
        #expect(room.stance == .docked)
    }

    @Test("Coming back down, the box rides in with the end and docks on it")
    func theBoxRidesIn() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 3000, to: 2500)
        #expect(room.boxDrop(at: Self.page(3000), depth: Self.depth) == Self.depth)
        #expect(room.boxDrop(at: Self.page(3900), depth: Self.depth) == 100)
        #expect(room.boxDrop(at: Self.page(3960), depth: Self.depth) == 40)
        #expect(Self.drag(&room, from: 2500, to: 4000) == [.docked])
        #expect(room.boxDrop(at: Self.page(3900), depth: Self.depth) == 0)
    }

    @Test("Reaching the first row brings the bar back and leaves the box away")
    func theTopBringsTheBarOnly() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 2000, to: 1500)
        #expect(Self.drag(&room, from: 1500, to: 0) == [.atTop])
        #expect(room.boxDrop(at: Self.page(0), depth: Self.depth) == Self.depth)
    }

    @Test("Reading on from the first row sends the bar away again after the same travel")
    func readingOnFromTheTop() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 2000, to: 0)
        #expect(Self.drag(&room, from: 0, to: 40).isEmpty)
        #expect(Self.drag(&room, from: 40, to: 300) == [.aside])
    }

    @Test("From the first row the arrow or the end brings the box home")
    func theBoxComesHomeFromTheTop() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 2000, to: 0)
        #expect(room.dock() == .docked)
        _ = Self.drag(&room, from: 2000, to: 0)
        #expect(room.stance == .atTop)
        #expect(room.scrolled(to: Self.page(4000), byReader: false, depth: Self.depth) == .docked)
    }

    @Test("A page whose first row and end are both in view docks rather than waiting at the top")
    func aShortRunDocks() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 2000, to: 0)
        #expect(room.released(toward: Self.page(0, end: 100), depth: Self.depth) == .docked)
    }

    @Test("A fling that will land on the end docks as the finger lifts")
    func aFlingHomeDocksAtOnce() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 3000, to: 2000)
        #expect(room.released(toward: Self.page(3200), depth: Self.depth) == nil)
        #expect(room.released(toward: Self.page(3992), depth: Self.depth) == .docked)
        #expect(room.stance == .docked)
    }

    @Test("A page let go short of the end stays there, the box as far in as the page brought it")
    func lettingGoNearTheEndStays() {
        for short in stride(from: 13.0, to: Self.depth, by: 1) {
            var room = ReadingRoom()
            _ = Self.drag(&room, from: 3000, to: 2000)
            let landing = Self.page(4000 - short)
            #expect(room.released(toward: landing, depth: Self.depth) == nil)
            #expect(room.stance == .aside)
            #expect(room.boxDrop(at: landing, depth: Self.depth) == short)
        }
    }

    @Test("A page released home is not sent away again by its own glide")
    func theGlideHomeIsNotReading() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 3000, to: 2000)
        #expect(room.released(toward: Self.page(4000), depth: Self.depth) == .docked)
        for offset in stride(from: 2000.0, through: 4000, by: 40) {
            #expect(room.scrolled(to: Self.page(offset), byReader: true, depth: Self.depth) == nil)
        }
        #expect(room.stance == .docked)
        #expect(Self.drag(&room, from: 4000, to: 3700) == [.aside])
    }

    @Test("A fling to the first row brings the bar home as the finger lifts, not the box")
    func aFlingToTheTopBringsTheBar() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 3000, to: 2000)
        #expect(room.released(toward: Self.page(0), depth: Self.depth) == .atTop)
        for offset in stride(from: 2000.0, through: 0, by: -40) {
            #expect(room.scrolled(to: Self.page(offset), byReader: true, depth: Self.depth) == nil)
        }
        #expect(room.stance == .atTop)
    }

    @Test("Docking is said once and forgets the travel, so the next drag counts afresh")
    func dockingResets() {
        var room = ReadingRoom()
        _ = Self.drag(&room, from: 3000, to: 2000)
        #expect(room.dock() == .docked)
        #expect(room.dock() == nil)
        #expect(Self.drag(&room, from: 2000, to: 1970).isEmpty)
        #expect(Self.drag(&room, from: 1970, to: 1900) == [.aside])
    }

    @Test("A page shorter than the window never steps aside")
    func aShortPageStays() {
        var room = ReadingRoom()
        #expect(Self.drag(&room, from: 0, to: 120, end: 100).isEmpty)
    }

    @Test("Docked, the box is drawn at home wherever the page is")
    func dockedIsHome() {
        let room = ReadingRoom()
        #expect(room.boxDrop(at: Self.page(100), depth: Self.depth) == 0)
    }

    @Test("Every iPhone either way up and a sideways iPad step aside; a tall page does not")
    func shortWindowsOnly() {
        func parts(_ height: Double) -> ReadingRoom.Parts {
            ReadingRoom.parts(
                windowHeight: height, barOnSide: false, laptopPose: false, enabled: true,
                screenReader: false)
        }
        #expect(parts(420) == ReadingRoom.Parts(header: true, box: true))
        #expect(parts(912) == ReadingRoom.Parts(header: true, box: true))
        #expect(parts(834) == ReadingRoom.Parts(header: true, box: true))
        #expect(parts(1133) == .none)
        #expect(parts(1194) == .none)
        #expect(parts(0) == .none)
    }

    @Test("A bar down the side stays, and the laptop pose keeps the box on its base")
    func posesKeepWhatCostsNoHeight() {
        let side = ReadingRoom.parts(
            windowHeight: 466, barOnSide: true, laptopPose: false, enabled: true, screenReader: false)
        #expect(side == ReadingRoom.Parts(header: false, box: true))
        let laptop = ReadingRoom.parts(
            windowHeight: 951, barOnSide: false, laptopPose: true, enabled: true, screenReader: false)
        #expect(laptop == ReadingRoom.Parts(header: true, box: false))
    }

    @Test("A phone's titleless header of floating buttons never steps aside; its box still does")
    func aFloatingHeaderStays() {
        let phone = ReadingRoom.parts(
            windowHeight: 844, barOnSide: false, headerFloats: true, laptopPose: false, enabled: true,
            screenReader: false)
        #expect(phone == ReadingRoom.Parts(header: false, box: true))
    }

    @Test("Turned off, or under a screen reader, nothing moves")
    func offAndSpoken() {
        #expect(
            ReadingRoom.parts(
                windowHeight: 420, barOnSide: false, laptopPose: false, enabled: false,
                screenReader: false) == .none)
        #expect(
            ReadingRoom.parts(
                windowHeight: 420, barOnSide: false, laptopPose: false, enabled: true,
                screenReader: true) == .none)
    }

    @Test("Stepping aside and back are two cues a hand tells apart, both under Touch")
    func theCuesAreDistinct() {
        let aside = HapticRecipe.beats(for: .stepAside)
        let back = HapticRecipe.beats(for: .stepBack)
        #expect(!aside.isEmpty && !back.isEmpty)
        #expect(aside != back)
        #expect(back.map(\.sharpness).max()! > aside.map(\.sharpness).max()!)
        #expect(HapticCue.Group.everyday.cues.contains(.stepAside))
        #expect(HapticCue.Group.everyday.cues.contains(.stepBack))
        #expect(HapticFallback.of(.stepAside, strength: 1) != nil)
        #expect(HapticFallback.of(.stepBack, strength: 1) != nil)
    }
}
