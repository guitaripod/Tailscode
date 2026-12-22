import Foundation
import Testing

@testable import TailscodeCore

@Suite("A pad over a surface")
struct PadFlightTests {
    /// A list that scrolls, as a client would have it: rows with names, of which the look has those in sight.
    private struct Page {
        var rows = 40
        var offset = 0.0
        let height = 400.0
        let row = 60.0
        var asks: [String] = []
        var turns: Set<String> = []

        func look() -> PadLook<String> {
            let seen = (0..<rows).filter { Double($0) * row - offset < height && Double($0 + 1) * row - offset > 0 }
            let names = seen.map { "row \($0)" }
            var room: Set<PadDirection> = []
            if offset > 0 { room.insert(.up) }
            if offset < Double(rows) * row - height { room.insert(.down) }
            return PadLook(
                names: names,
                spots: seen.map { PadSpot(frame: SplitRect(x: 0, y: Double($0) * row - offset, width: 300, height: row - 4), area: 0) },
                areas: [PadArea(frame: SplitRect(x: 0, y: 0, width: 300, height: height), room: room)],
                turns: Set(names.indices.filter { turns.contains(names[$0]) }), asks: names.indices.filter { asks.contains(names[$0]) })
        }

        mutating func scroll(_ way: PadDirection) {
            offset = min(max(0, offset + (way == .down ? 1 : -1) * height * 0.6), Double(rows) * row - height)
        }

        mutating func reveal(_ name: String) {
            guard let index = Int(name.split(separator: " ")[1]) else { return }
            offset = min(max(offset, Double(index + 1) * row - height), Double(index) * row)
        }
    }

    private func moved(_ way: PadDirection, step: Int = 0, at time: Double = 1) -> PadEvent { PadEvent(.moved(way, step: step), time: time) }

    private func go(_ way: PadDirection, _ flight: inout PadFlight<String>, _ page: inout Page, step: Int = 0) {
        var deeds = flight.take(moved(way, step: step), page.look(), PadScene(.list))
        var tries = 0
        while case .scroll(_, let way)? = deeds.first, tries < 8 {
            page.scroll(way)
            deeds = flight.again(page.look())
            tries += 1
        }
        if case .stand(let name, _)? = deeds.first { page.reveal(name) }
    }

    @Test func everyRowOfALongListIsStoodOnInItsTurnAndBack() {
        var flight = PadFlight<String>(), page = Page()
        for row in 0..<page.rows {
            go(.down, &flight, &page)
            #expect(flight.name == "row \(row)")
        }
        go(.down, &flight, &page, step: 3)
        #expect(flight.name == "row 39")
        for row in (0..<page.rows - 1).reversed() {
            go(.up, &flight, &page)
            #expect(flight.name == "row \(row)")
        }
    }

    @Test func theFirstPressOnlyShowsWhereTheRingIs() {
        var flight = PadFlight<String>()
        let page = Page()
        let press = PadEvent(.pressed(.a), time: 1, down: PadButtons([.a]))
        #expect(flight.take(press, page.look(), PadScene(.list)) == [.stand("row 0", isMove: true)])
        #expect(flight.take(press, page.look(), PadScene(.list, ground: .plain)) == [.run(.press, on: "row 0")])
    }

    @Test func aButtonThatDoesSomethingDoesItAtOnce() {
        var flight = PadFlight<String>()
        let press = PadEvent(.pressed(.b), time: 1, down: PadButtons([.b]))
        #expect(flight.take(press, Page().look(), PadScene(.list, can: [.back])) == [.run(.back, on: nil)])
    }

    @Test func leftAndRightTurnASliderAndUpAndDownLeaveIt() {
        var flight = PadFlight<String>(), page = Page()
        page.turns = ["row 1"]
        flight.stand(on: "row 1", page.look())
        #expect(flight.take(moved(.right), page.look(), PadScene(.list)) == [.turn("row 1", .right)])
        #expect(flight.take(moved(.left, step: 4), page.look(), PadScene(.list)) == [.turn("row 1", .left)])
        #expect(flight.take(moved(.down), page.look(), PadScene(.list)) == [.stand("row 2", isMove: true)])
    }

    @Test func theRingGoesToAnApprovalWhileTheHandRests() {
        var flight = PadFlight<String>(), page = Page()
        _ = flight.take(moved(.down, at: 10), page.look(), PadScene(.chat))
        page.asks = ["row 3"]
        #expect(flight.follow(page.look(), at: 10.5) == [])
        #expect(flight.name == "row 0")
        page.asks = []
        _ = flight.follow(page.look(), at: 11)
        page.asks = ["row 4"]
        #expect(flight.follow(page.look(), at: 12) == [.stand("row 4", isMove: false)])
        #expect(flight.follow(page.look(), at: 20) == [])
        _ = flight.take(moved(.up, at: 21), page.look(), PadScene(.chat))
        #expect(flight.follow(page.look(), at: 30) == [])
        #expect(flight.name == "row 3")
    }

    @Test func anApprovalUnderAThumbStaysWhereItIs() {
        var flight = PadFlight<String>(), page = Page()
        page.asks = ["row 2"]
        flight.stand(on: "row 2", page.look())
        _ = flight.follow(page.look(), at: 0)
        #expect(flight.take(PadEvent(.pressed(.a), time: 5, down: PadButtons([.a])), page.look(), PadScene(.asking, ground: .held)) == [.begin(.press, on: "row 2")])
        page.asks = ["row 1", "row 2"]
        #expect(flight.follow(page.look(), at: 5.5) == [])
        #expect(flight.tick(at: 5.81, page.look()) == [.run(.press, on: "row 2")])
    }

    @Test func talkingIsSentTakenBackOrLetGoOf() {
        let scene = PadScene(.writing, ground: .plain, can: [.talk, .send, .back, .erase])
        func talk(_ next: PadEvent) -> [PadDeed<String>] {
            var flight = PadFlight<String>()
            let look = Page().look()
            flight.stand(on: "row 0", look)
            _ = flight.take(PadEvent(.pressed(.y), time: 0, down: PadButtons([.y])), look, scene)
            #expect(flight.take(PadEvent(.held(.y), time: 0.4, down: PadButtons([.y])), look, scene) == [.begin(.talk, on: "row 0")])
            return flight.take(next, look, scene)
        }
        #expect(talk(PadEvent(.released(.y, after: 2), time: 2)) == [.end(.talk, on: "row 0", .released)])
        #expect(talk(PadEvent(.pressed(.r2), time: 2, down: PadButtons([.y, .r2]))) == [.end(.talk, on: "row 0", .sent)])
        #expect(talk(PadEvent(.pressed(.b), time: 2, down: PadButtons([.y, .b]))) == [.end(.talk, on: "row 0", .takenBack)])
        #expect(talk(PadEvent(.pressed(.x), time: 2, down: PadButtons([.y, .x]))) == [.end(.talk, on: "row 0", .cut), .run(.erase, on: "row 0")])
    }

    @Test func aRowThatGoesGivesTheRingToItsNeighbourAndSaysSo() {
        var flight = PadFlight<String>(), page = Page()
        page.rows = 5
        flight.stand(on: "row 4", page.look())
        page.rows = 4
        #expect(flight.follow(page.look(), at: 3) == [.stand("row 3", isMove: false)])
        #expect(flight.leave() == [])
        #expect(flight.name == nil)
    }

    @Test func aMoveThatCannotBeScrolledToGivesUp() {
        var flight = PadFlight<String>()
        let look = PadLook(
            names: ["long"], spots: [PadSpot(frame: SplitRect(x: 0, y: 0, width: 300, height: 9000), area: 0)],
            areas: [PadArea(frame: SplitRect(x: 0, y: 0, width: 300, height: 400), room: [.down])])
        flight.stand(on: "long", look)
        #expect(flight.take(moved(.down), look, PadScene(.chat)) == [.scroll(area: 0, .down)])
        var rounds = 0
        while flight.waits, rounds < 20 {
            #expect(flight.again(look) == [.scroll(area: 0, .down)])
            rounds += 1
        }
        #expect(rounds < 6)
    }

    @Test func nothingToStandOnIsNoTrouble() {
        var flight = PadFlight<String>()
        #expect(flight.take(moved(.down), PadLook(), PadScene(.sheet)) == [.refuse(.down)])
        #expect(flight.follow(PadLook(), at: 1) == [])
        flight.stand(near: (4, 4), PadLook())
        #expect(flight.name == nil)
    }
}
