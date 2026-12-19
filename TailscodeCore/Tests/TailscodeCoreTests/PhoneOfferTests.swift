import Foundation
import Testing

@testable import TailscodeCore

@Suite("Phone offer")
struct PhoneOfferTests {
    private func shown(
        resting: Bool = false, carriesPhone: Bool = false, looked: Bool = true, ownsMachine: Bool = true,
        anotherCardShown: Bool = false, sidebarHeight: Double = 900
    ) -> Bool {
        PhoneOffer.isShown(
            resting: resting, carriesPhone: carriesPhone, looked: looked, ownsMachine: ownsMachine,
            anotherCardShown: anotherCardShown, sidebarHeight: sidebarHeight)
    }

    private func scratch() -> UserDefaults {
        let name = "phone-offer-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private let day: TimeInterval = 86400

    @Test("the card waits for a machine of the person's own, and for the machines to be asked for phones")
    func waitsForAMachine() {
        #expect(!shown(ownsMachine: false))
        #expect(!shown(looked: false))
        #expect(shown())
    }

    @Test("a person whose machines heard from a phone never sees it, nor one whose card rests")
    func phoneAndRest() {
        #expect(!shown(carriesPhone: true))
        #expect(!shown(resting: true))
    }

    @Test("the card yields to another card and to a short sidebar")
    func yields() {
        #expect(!shown(anotherCardShown: true))
        #expect(!shown(sidebarHeight: PhoneOffer.shortestSidebar - 1))
        #expect(shown(sidebarHeight: PhoneOffer.shortestSidebar))
    }

    @Test("hidden once, it rests through its release and three weeks, and comes back with the next update after")
    func firstRest() {
        let t0 = Date(timeIntervalSince1970: 1_900_000_000)
        let rest = PhoneOffer.Rest().hidden(release: "2.0.3", now: t0)
        #expect(rest.holds(release: "2.0.3", now: t0.addingTimeInterval(400 * day)), "never back in the release it was hidden in")
        #expect(rest.holds(release: "2.0.4", now: t0.addingTimeInterval(20 * day)), "nor with an update days later")
        #expect(!rest.holds(release: "2.0.4", now: t0.addingTimeInterval(22 * day)))
    }

    @Test("hidden twice, it rests nine weeks, and the third hide is for good")
    func laterRests() {
        let t0 = Date(timeIntervalSince1970: 1_900_000_000)
        let twice = PhoneOffer.Rest().hidden(release: "2.0.3", now: t0).hidden(release: "2.1.0", now: t0)
        #expect(twice.holds(release: "2.2.0", now: t0.addingTimeInterval(62 * day)))
        #expect(!twice.holds(release: "2.2.0", now: t0.addingTimeInterval(64 * day)))
        let thrice = twice.hidden(release: "2.2.0", now: t0)
        #expect(thrice.holds(release: "9.0.0", now: t0.addingTimeInterval(4000 * day)))
        #expect(!PhoneOffer.Rest().holds(release: "2.0.3", now: t0), "a card never hidden does not rest")
    }

    @Test("a hide is kept in the defaults and read back as the same rest")
    func hideIsKept() {
        let defaults = scratch()
        let t0 = Date(timeIntervalSince1970: 1_900_000_000)
        #expect(!PhoneOffer.isResting(release: "2.0.3", now: t0, defaults: defaults))
        PhoneOffer.hide(release: "2.0.3", now: t0, defaults: defaults)
        #expect(PhoneOffer.rest(defaults: defaults) == PhoneOffer.Rest(hides: 1, release: "2.0.3", at: t0))
        #expect(PhoneOffer.isResting(release: "2.0.3", now: t0.addingTimeInterval(30 * day), defaults: defaults))
        #expect(!PhoneOffer.isResting(release: "2.1.0", now: t0.addingTimeInterval(30 * day), defaults: defaults))
    }

    @Test("a machine that heard from a phone keeps the card away for weeks, and silence or none brings nothing")
    func phonesAreNoted() {
        let defaults = scratch()
        let t0 = Date(timeIntervalSince1970: 1_900_000_000)
        PhoneOffer.note(phones: [nil, 0], now: t0, defaults: defaults)
        #expect(!PhoneOffer.carriesPhone(now: t0, defaults: defaults))
        PhoneOffer.note(phones: [0, 1], now: t0, defaults: defaults)
        #expect(PhoneOffer.carriesPhone(now: t0.addingTimeInterval(44 * day), defaults: defaults))
        #expect(!PhoneOffer.carriesPhone(now: t0.addingTimeInterval(46 * day), defaults: defaults))
    }

    @Test("the screens go round in order and come back to the first")
    func goesRound() {
        var stop = PhoneOffer.Stop.approve
        var seen: [PhoneOffer.Stop] = []
        for _ in PhoneOffer.Stop.allCases {
            seen.append(stop)
            stop = stop.next()
        }
        #expect(seen == PhoneOffer.Stop.allCases)
        #expect(stop == .approve)
    }

    @Test("every screen says something of its own")
    func captionsDiffer() {
        let captions = PhoneOffer.Stop.allCases.map(\.caption)
        #expect(Set(captions).count == captions.count)
        #expect(captions.allSatisfy { !$0.isEmpty })
        #expect(captions.contains(PhoneOffer.longestCaption))
        #expect(captions.allSatisfy { $0.count <= PhoneOffer.longestCaption.count })
    }

    @Test("an owner of Pro is told it comes along")
    func priceForAnOwner() {
        #expect(PhoneOffer.price(ownsPro: false) != PhoneOffer.price(ownsPro: true))
        #expect(PhoneOffer.byline(ownsPro: false).replacingOccurrences(of: "\u{00A0}", with: " ").hasPrefix(PhoneOffer.title))
    }

    @Test("a narrow card breaks the byline between the name and the price, never inside either")
    func bylineBreaks() {
        for owns in [false, true] {
            let line = PhoneOffer.byline(ownsPro: owns)
            #expect(line.split(separator: " ", omittingEmptySubsequences: false).count == 3)
            #expect(line.replacingOccurrences(of: "\u{00A0}", with: " ") == PhoneOffer.title + " · " + PhoneOffer.price(ownsPro: owns))
        }
    }

    @Test("the listing is the store's page for the app")
    func listing() {
        #expect(URL(string: PhoneOffer.listing)?.host == "apps.apple.com")
    }

    @Test("every screen is drawn inside the phone, its words inside the screen")
    func marksStayInside() {
        let phone = PhoneArt.Box(0, 0, PhoneArt.width, PhoneArt.height)
        for stop in PhoneOffer.Stop.allCases {
            let marks = PhoneArt.marks(for: stop)
            #expect(marks.count > 12, "\(stop) draws a screen")
            for mark in marks {
                for box in boxes(of: mark) {
                    #expect(contains(phone, box), "\(stop): \(mark) leaves the phone")
                }
            }
            for mark in marks.dropFirst(2).dropLast() {
                for box in boxes(of: mark) {
                    #expect(contains(PhoneArt.screen, box), "\(stop): \(mark) leaves the screen")
                }
            }
        }
    }

    @Test("the screens differ from one another")
    func screensDiffer() {
        let drawn = PhoneOffer.Stop.allCases.map { PhoneArt.marks(for: $0) }
        #expect(Set(drawn).count == drawn.count)
    }

    @Test("the body, the screen and the rim frame every stop")
    func framed() {
        for stop in PhoneOffer.Stop.allCases {
            let marks = PhoneArt.marks(for: stop)
            guard case .fill(let body, _, .shade, _) = marks.first,
                case .fill(let screen, _, .ground, _) = marks.dropFirst().first,
                case .outline(let rim, _, .label, _, _) = marks.last
            else {
                Issue.record("\(stop) is not framed")
                continue
            }
            #expect(body == rim)
            #expect(screen == PhoneArt.screen)
        }
    }

    @Test("the hand rests on a phone, then moves along by one")
    func handMoves() {
        #expect(PhoneFan.phase(at: 0) == 0)
        #expect(PhoneFan.phase(at: PhoneFan.cycle - PhoneFan.move - 0.01) == 0)
        #expect(!PhoneFan.isMoving(at: 1))
        #expect(PhoneFan.isMoving(at: PhoneFan.cycle - PhoneFan.move / 2))
        let midway = PhoneFan.phase(at: PhoneFan.cycle - PhoneFan.move / 2)
        #expect(midway > 0.4 && midway < 0.6)
        #expect(abs(PhoneFan.phase(at: PhoneFan.cycle) - 1) < 0.0001)
        #expect(abs(PhoneFan.phase(at: PhoneFan.cycle * 5 + 0.1) - 5) < 0.0001)
    }

    @Test("the phone in front is painted last, upright and whole")
    func frontOnTop() {
        let count = PhoneOffer.Stop.allCases.count
        for along in 0..<8 {
            let poses = PhoneFan.poses(count: count, phase: Double(along))
            let front = PhoneFan.front(of: count, at: Double(along))
            #expect(poses.last?.card == front)
            #expect(poses.last?.roll == 0 && poses.last?.scale == 1 && poses.last?.dim == 0)
            #expect(poses.allSatisfy { $0.opacity > 0 && $0.opacity <= 1 })
        }
    }

    @Test("phones fan out to both sides and lean away from the front")
    func fansBothWays() {
        let poses = PhoneFan.poses(count: 4, phase: 0)
        #expect(poses.contains { $0.seat < 0 } && poses.contains { $0.seat > 0 })
        for pose in poses where pose.seat != 0 {
            #expect((pose.roll > 0) == (pose.seat > 0))
            #expect(pose.scale < 1 && pose.dim > 0)
        }
    }

    private func boxes(of mark: PhoneArt.Mark) -> [PhoneArt.Box] {
        switch mark {
        case .fill(let box, _, _, _), .outline(let box, _, _, _, _), .clock(_, _, let box):
            return [box]
        case .stroke(let spots, _, _, let width):
            return spots.map { PhoneArt.Box($0.x - width / 2, $0.y - width / 2, width, width) }
        case .shape(let spots, _, _):
            return spots.map { PhoneArt.Box($0.x, $0.y, 0, 0) }
        case .wash, .glow:
            return []
        }
    }

    private func contains(_ outer: PhoneArt.Box, _ inner: PhoneArt.Box) -> Bool {
        inner.x >= outer.x - 0.001 && inner.top >= outer.top - 0.001
            && inner.x + inner.width <= outer.x + outer.width + 0.001
            && inner.top + inner.height <= outer.top + outer.height + 0.001
    }
}
