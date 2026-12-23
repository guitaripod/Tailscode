import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A lifted agent's way out, over the page and home, whatever page it is on.
@Suite struct FaceJourneyTests {
    private struct Page {
        let name: String
        let title: FaceJourney.Area
        let pane: FaceJourney.Area
        let box: FaceJourney.Area
    }

    /// A phone with its keyboard down and up, the small phone, a tablet's narrow and wide columns, and
    /// a desktop's whole window and its right half with the title off over the left.
    private static let pages = [
        Page(name: "phone", title: .init(x: 172, y: 58, width: 46, height: 46), pane: .init(x: 0, y: 0, width: 390, height: 844), box: .init(x: 12, y: 690, width: 366, height: 92)),
        Page(name: "phone typing", title: .init(x: 172, y: 58, width: 46, height: 46), pane: .init(x: 0, y: 0, width: 390, height: 844), box: .init(x: 12, y: 400, width: 366, height: 92)),
        Page(name: "small phone", title: .init(x: 166, y: 44, width: 44, height: 44), pane: .init(x: 0, y: 0, width: 375, height: 812), box: .init(x: 12, y: 330, width: 351, height: 92)),
        Page(name: "tablet column", title: .init(x: 330, y: 30, width: 44, height: 44), pane: .init(x: 320, y: 0, width: 420, height: 1100), box: .init(x: 340, y: 960, width: 380, height: 92)),
        Page(name: "tablet", title: .init(x: 340, y: 30, width: 44, height: 44), pane: .init(x: 320, y: 0, width: 860, height: 820), box: .init(x: 400, y: 690, width: 700, height: 92)),
        Page(name: "desktop", title: .init(x: 760, y: 6, width: 34, height: 34), pane: .init(x: 280, y: 48, width: 1320, height: 900), box: .init(x: 480, y: 820, width: 900, height: 100)),
        Page(name: "desktop split", title: .init(x: 760, y: 6, width: 34, height: 34), pane: .init(x: 1120, y: 48, width: 480, height: 900), box: .init(x: 1130, y: 820, width: 460, height: 100)),
    ]

    private static func move(_ tier: PowerTier, begins: Bool = true) -> PowerMoment {
        begins ? Power.standard.arrival(at: tier)! : Power.standard.moment(from: .rest, to: tier)!
    }

    private static func whole(on page: Page, begins: Bool) -> Double {
        FaceLift.side(width: page.pane.width, height: page.pane.height, begins: begins, wear: Power.standard.wear(.send)) * 1.1
    }

    /// Every way home over every page, called up out of the box and out of the title.
    private static func journeys(_ tier: PowerTier) -> [(name: String, page: Page, journey: FaceJourney)] {
        pages.flatMap { page in
            FaceFlight.Route.far.flatMap { route in
                [true, false].map { called in
                    let laid = FaceJourney(
                        move(tier), begins: true, whole: whole(on: page, begins: true), title: page.title, pane: page.pane, box: page.box,
                        calledUp: called, seed: "seed")
                    let journey = FaceJourney.fitted(
                        FaceJourney(
                            move: laid.move, from: laid.from, stand: laid.stand, home: laid.home, flight: FaceFlight(route),
                            room: 1.6 * laid.stand.side),
                        between: min(page.pane.x, page.title.x), max(page.pane.x + page.pane.width, page.title.x + page.title.width))
                    return ("\(route) on a \(page.name)\(called ? ", called up" : "")", page, journey)
                }
            }
        }
    }

    @Test("every way home begins where the agent stands and ends exactly on its title, at the title's size, when the power is spent")
    func arrives() {
        for (name, page, journey) in Self.journeys(.two) {
            let start = journey.stance(at: 0), stood = journey.stance(at: journey.move.impact)
            #expect(start.x == journey.from.x && start.y == journey.from.y, "\(name)")
            #expect(abs(stood.x - journey.stand.x) < 1e-6 && abs(stood.y - journey.stand.y) < 1e-6 && abs(stood.a - 1) < 1e-9, "\(name)")
            let landed = journey.stance(at: journey.landsAt), over = journey.stance(at: journey.endsAt)
            for stance in [landed, over] {
                #expect(abs(stance.x - page.title.middle.x) < 1e-6 && abs(stance.y - page.title.middle.y) < 1e-6, "\(name)")
            }
            #expect(abs(over.a * journey.stand.side - page.title.width) < 1e-6 && abs(over.a - over.d) < 1e-6 && abs(over.b) + abs(over.c) < 1e-6, "\(name)")
            #expect(over.alpha == 1 && journey.landsAt == journey.move.duration, "\(name)")
        }
    }

    @Test("the agent never jumps: from one frame to the next it moves, turns and grows a little")
    func neverJumps() {
        for tier in [PowerTier.rest, .three, .five] {
            for (name, _, journey) in Self.journeys(tier) {
                var last = journey.stance(at: 0)
                let far = hypot(journey.stand.x - journey.home.x, journey.stand.y - journey.home.y)
                for frame in 1..<Int(journey.landsAt * 120) {
                    let now = journey.stance(at: Double(frame) / 120)
                    let step = ((now.x - last.x) * (now.x - last.x) + (now.y - last.y) * (now.y - last.y)).squareRoot()
                    #expect(step < max(40, 0.1 * far), "\(name) jumps \(step) at \(frame)")
                    #expect(max(abs(now.a - last.a), abs(now.b - last.b), abs(now.c - last.c), abs(now.d - last.d)) < 0.2, "\(name) at \(frame)")
                    let whole = [now.x, now.y, now.a, now.b, now.c, now.d, now.alpha].allSatisfy { $0.isFinite }
                    #expect(whole, "\(name)")
                    last = now
                }
            }
        }
    }

    @Test("the agent stands clear of its title and its box and never leaves the page on its way home")
    func staysOnThePage() {
        for (name, page, journey) in Self.journeys(.four) {
            let half = journey.stand.side / 2
            #expect(journey.stand.y - half > page.title.y + page.title.height, "\(name) stands on the title")
            #expect(journey.stand.y + half < page.box.y, "\(name) stands on the box")
            let left = min(page.pane.x, page.title.x), right = max(page.pane.x + page.pane.width, page.title.x + page.title.width)
            for time in stride(from: journey.leavesAt, through: journey.landsAt, by: 1.0 / 60) {
                let stance = journey.stance(at: time)
                let size = journey.stand.side * journey.size(at: journey.progress(at: time))
                let middle = page.title.middle.x
                #expect(stance.x - 0.5 * size >= min(left, middle - 0.6 * size), "\(name) at \(time)")
                #expect(stance.x + 0.5 * size <= max(right, middle + 0.6 * size), "\(name) at \(time)")
                #expect(stance.y > page.title.y - 0.2 * size, "\(name) at \(time)")
            }
        }
    }

    @Test("a phone has room for every way home, and no two new chats in a row take the same one")
    func waysHome() {
        let phone = Self.journeys(.one).filter { $0.page.name == "phone" }
        #expect(Set(phone.map(\.journey.flight.route)) == Set(FaceFlight.Route.far))
        var last: FaceFlight.Route?
        var seen: Set<FaceFlight.Route> = [], ways: Set<Double> = []
        for _ in 0..<200 {
            let flight = FaceFlight.drawn(for: UUID().uuidString, after: last)
            #expect(flight.route != last && flight.route != .straight)
            last = flight.route
            seen.insert(flight.route)
            ways.insert(flight.way)
        }
        #expect(seen == Set(FaceFlight.Route.far) && ways == [1, -1])
    }

    @Test("a climb in a chat under way lifts as it always has: just under the title and straight back")
    func climbsGoStraight() {
        let page = Self.pages[0], whole = Self.whole(on: page, begins: false)
        let journey = FaceJourney(
            Self.move(.two, begins: false), begins: false, whole: whole, title: page.title, pane: page.pane, box: page.box, seed: "seed")
        #expect(journey.flight.route == .straight && journey.from == journey.home)
        #expect(journey.stand.y < page.pane.middle.y)
        for time in stride(from: 0.0, through: journey.landsAt - 0.001, by: 0.01) {
            let was = FaceLift.flight(at: time, duration: journey.move.duration, shrunk: page.title.width / whole)
            let now = journey.stance(at: time)
            #expect(abs(now.a - was.scale) < 1e-9 && now.b == 0 && now.alpha == 1)
            #expect(abs(now.y - (journey.home.y + (journey.stand.y - journey.home.y) * was.share)) < 1e-6)
        }
    }

    @Test("a page with nowhere to fly takes the agent straight home")
    func noRoom() {
        let journey = FaceJourney(
            Self.move(.one), begins: true, whole: 100, title: .init(x: 40, y: 0, width: 40, height: 40),
            pane: .init(x: 0, y: 40, width: 120, height: 120), box: nil, seed: "seed")
        #expect(journey.flight.route == .straight)
        #expect(journey.stance(at: journey.endsAt).x == 60)
    }

    @Test("a title that moves while its agent is out is still the one it lands in")
    func followsTheTitle() {
        for (name, _, before) in Self.journeys(.two) {
            var journey = before
            let stood = journey.stance(at: journey.leavesAt)
            journey.lands(at: .init(x: before.home.x - 60, y: before.home.y, side: before.home.side))
            let still = journey.stance(at: journey.leavesAt)
            #expect(abs(still.x - stood.x) < 1e-6 && abs(still.y - stood.y) < 1e-6, "\(name)")
            #expect(abs(journey.stance(at: journey.landsAt).x - (before.home.x - 60)) < 1e-6, "\(name)")
        }
    }

    @Test("a leg handed over whole starts and ends on time and misses nothing that moves")
    func legs() {
        for (name, _, journey) in Self.journeys(.three) {
            let out = journey.times(.out), home = journey.times(.home)
            #expect(out.first == 0 && out.last == journey.leavesAt && home.first == journey.leavesAt && home.last == journey.endsAt, "\(name)")
            #expect(zip(out, out.dropFirst()).allSatisfy { $0 < $1 } && zip(home, home.dropFirst()).allSatisfy { $0 < $1 }, "\(name)")
            #expect(abs(journey.stance(at: out[out.count - 2]).y - journey.stand.y) < 1e-6, "\(name)")
            #expect(out.count + home.count < 200, "\(name)")
        }
    }
}

/// The light a journey throws on the page.
@Suite struct FaceWakeTests {
    private static func journey(_ tier: PowerTier, _ route: FaceFlight.Route) -> FaceJourney {
        FaceJourney(
            move: Power.standard.arrival(at: tier)!, from: .init(x: 195, y: 736, side: 46),
            stand: .init(x: 195, y: 370, side: 139), home: .init(x: 195, y: 81, side: 46), flight: FaceFlight(route), room: 90)
    }

    @Test("every light keeps the same points for the whole of its life, so a compositor may be handed them, and none is ever out of bounds")
    func partsKeepTheirShape() {
        for tier in PowerTier.allCases {
            for route in FaceFlight.Route.allCases {
                for dark in [true, false] {
                    let journey = Self.journey(tier, route)
                    let wake = FaceWake(journey, dark: dark, wear: Power.standard.wear(.send))
                    #expect(!wake.parts.isEmpty)
                    for (index, part) in wake.parts.enumerated() {
                        let name = "\(route) \(tier) part \(index)"
                        #expect(part.starts >= 0 && part.ends > part.starts && part.ends <= journey.endsAt + 1e-9, "\(name)")
                        let count = part.light(at: part.starts).outline.steps.count
                        for share in stride(from: 0.0, through: 1, by: 0.05) {
                            let light = part.light(at: part.starts + share * part.lasts)
                            #expect(light.outline.steps.count == count && count > 0, "\(name)")
                            #expect((0...1).contains(light.alpha) && light.line >= 0, "\(name)")
                            #expect(light.color == part.light(at: part.starts).color, "\(name)")
                            #expect(light.outline.steps.allSatisfy { Self.isOnThePage($0) }, "\(name)")
                        }
                        #expect(part.light(at: part.ends).alpha < 0.02 || Self.span(part.light(at: part.ends).outline) < 3, "\(name) is cut off")
                    }
                }
            }
        }
    }

    private static func isOnThePage(_ step: BrandOutline.Step) -> Bool {
        switch step {
        case .move(let x, let y), .line(let x, let y), .curve(_, _, _, _, let x, let y): return (-600...1000).contains(x) && (-600...1500).contains(y)
        case .close: return true
        }
    }

    /// The most any one of the outline's pieces spans.
    private static func span(_ outline: BrandOutline) -> Double {
        var most = 0.0, xs: [Double] = []
        for step in outline.steps {
            switch step {
            case .move(let x, _): xs = [x]
            case .line(let x, _), .curve(_, _, _, _, let x, _): xs.append(x)
            case .close: most = max(most, (xs.max() ?? 0) - (xs.min() ?? 0))
            }
        }
        return most
    }

    @Test("the blow is thrown on the blow and the landing on the landing, and an agent at rest throws no blow")
    func onTheFrame() {
        let journey = Self.journey(.four, .swoop), wear = Power.standard.wear(.send)
        let wake = FaceWake(journey, dark: true, wear: wear)
        #expect(wake.flashes.map(\.starts) == [journey.move.impact, journey.landsAt])
        #expect(wake.flashes[0].glow(at: journey.move.impact - 0.01).alpha == 0 && wake.flashes[0].glow(at: journey.move.impact).alpha > 0.3)
        #expect(wake.parts.contains { $0.starts == journey.move.impact } && wake.parts.contains { $0.starts == journey.landsAt })
        let rest = FaceWake(Self.journey(.rest, .loop), dark: true, wear: wear)
        #expect(rest.flashes.count == 1 && rest.parts.count < wake.parts.count)
        let legs = [FaceJourney.Leg.out, .home].map { FaceWake(journey, leg: $0, dark: true, wear: wear) }
        #expect(legs.map(\.parts.count).reduce(0, +) == wake.parts.count && legs.map(\.flashes.count) == [1, 1])
    }
}
