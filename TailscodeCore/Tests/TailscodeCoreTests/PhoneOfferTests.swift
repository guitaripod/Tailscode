import Foundation
import Testing

@testable import TailscodeCore

@Suite("Phone offer")
struct PhoneOfferTests {
    @Test("the card waits for a machine of the person's own")
    func waitsForAMachine() {
        #expect(!PhoneOffer.isShown(hidden: false, ownsMachine: false, anotherCardShown: false, sidebarHeight: 900))
        #expect(PhoneOffer.isShown(hidden: false, ownsMachine: true, anotherCardShown: false, sidebarHeight: 900))
    }

    @Test("a hidden card stays gone")
    func hiddenStaysGone() {
        #expect(!PhoneOffer.isShown(hidden: true, ownsMachine: true, anotherCardShown: false, sidebarHeight: 900))
    }

    @Test("the card yields to another card and to a short sidebar")
    func yields() {
        #expect(!PhoneOffer.isShown(hidden: false, ownsMachine: true, anotherCardShown: true, sidebarHeight: 900))
        #expect(
            !PhoneOffer.isShown(
                hidden: false, ownsMachine: true, anotherCardShown: false,
                sidebarHeight: PhoneOffer.shortestSidebar - 1))
        #expect(
            PhoneOffer.isShown(
                hidden: false, ownsMachine: true, anotherCardShown: false, sidebarHeight: PhoneOffer.shortestSidebar))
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
