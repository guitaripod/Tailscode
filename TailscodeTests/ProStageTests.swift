import CoreGraphics
import MidgarStage
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// What the Pro screens hang on the shared stage, and how they are lit and celebrated.
@MainActor
struct ProStageTests {
    private let dark = ProStage.Inks(
        accent: MidgarHeroColor(hex: 0x3373F2), info: MidgarHeroColor(hex: 0x5E5CE6),
        special: MidgarHeroColor(hex: 0xBF5AF2), surface: MidgarHeroColor(hex: 0x2C2C2E),
        label: MidgarHeroColor(hex: 0xFFFFFF))
    private let light = ProStage.Inks(
        accent: MidgarHeroColor(hex: 0x3373F2), info: MidgarHeroColor(hex: 0x5856D6),
        special: MidgarHeroColor(hex: 0xAF52DE), surface: MidgarHeroColor(hex: 0xFFFFFF),
        label: MidgarHeroColor(hex: 0x000000))

    private func machines(_ count: Int) -> [ProStage.Machine] {
        let tint = MidgarHeroColor(hex: 0xE68C6B)
        return (0..<count).map { ProStage.Machine(id: "m\($0)", name: "studio\($0)", symbol: "sparkles", tint: tint) }
    }

    @Test func aGateLeadsWithItsOwnSymbolOverTheMachines() {
        #expect(ProStage.subject(gate: "checkmark.shield", machines: machines(3)) == .symbol("checkmark.shield"))
    }

    @Test func theMachinesHangAsAHandOfFiveAtMost() {
        #expect(ProStage.subject(gate: nil, machines: machines(2)) == .machines(machines(2)))
        #expect(ProStage.subject(gate: nil, machines: machines(9)) == .machines(Array(machines(9).prefix(5))))
    }

    @Test func aCopyWithNoMachineHangsProsOwnSymbol() {
        #expect(ProStage.subject(gate: nil, machines: []) == .symbol(ProStage.proSymbol))
    }

    @Test func aHandIsFannedAndOneCardStandsAlone() {
        #expect(ProStage.look(dark, for: .machines(machines(3))).arrangement == .fan)
        #expect(ProStage.look(dark, for: .machines(machines(1))).arrangement == .spotlight)
        #expect(ProStage.look(dark, for: .symbol("sparkles")).arrangement == .spotlight)
    }

    @Test func theLightIsMixedFromTheThemesOwnColours() {
        let look = ProStage.look(light, for: .symbol("sparkles"))
        #expect(look.atmosphere == .aurora)
        #expect(look.palette == [light.accent, light.info, light.special, light.accent])
        #expect(ProStage.look(dark, for: .symbol("sparkles")) != look)
    }

    @Test func theSidebarsStageMovesInTheThemesColoursAtFullBrightness() throws {
        let tour = try #require(tour(listed))
        let look = ProStage.sidebarLook(dark, for: .tour(tour))
        #expect(look.atmosphere == .rain)
        #expect(look.motes == .none)
        #expect(look.arrangement == .fan)
        #expect(look.cardHeight < ProStage.look(dark, for: .tour(tour)).cardHeight)
        for (lit, ink) in zip(look.palette, [dark.accent, dark.info, dark.special, dark.accent]) {
            #expect(max(lit.red, lit.green, lit.blue) == 1)
            #expect(min(lit.red, lit.green, lit.blue) >= 0.25)
            #expect(lit == ProStage.lit(ink))
        }
    }

    @Test func anOwnersFloorRainsAtFullBrightness() {
        let floor = ProStage.floorLook(dark)
        #expect(floor.atmosphere == .rain)
        #expect(floor.motes == .none)
        #expect(floor.palette.allSatisfy { max($0.red, $0.green, $0.blue) == 1 })
    }

    @Test func aTileWearsItsAgentsColourOverTheThemesSurface() throws {
        let tile = try #require(ProStage.tile(for: machines(1)[0], inks: dark))
        #expect(tile.width == 400)
        #expect(tile.height == 500)
        let top = try pixel(of: tile, x: 200, fromTop: 4)
        let foot = try pixel(of: tile, x: 8, fromTop: 492)
        #expect(foot == [0x2C, 0x2C, 0x2E])
        #expect(top[0] > foot[0] + 40)
    }

    @Test func cardsAreKeptUntilAMachineOrTheThemeChanges() async {
        let hand = ProStage.Subject.machines(machines(3))
        let first = await ProStage.cards(for: hand, inks: dark).map(\.id)
        #expect(first.count == 3)
        #expect(Set(first).count == 3)
        #expect(await ProStage.cards(for: hand, inks: dark).map(\.id) == first)
        #expect(await ProStage.cards(for: hand, inks: light).map(\.id) != first)
        var renamed = machines(3)
        renamed[1].name = "forge"
        #expect(await ProStage.cards(for: .machines(renamed), inks: dark).map(\.id) != first)
    }

    @Test func aSymbolIsOneCutOutCardInAnInkBetweenAccentAndLabel() async {
        let cards = await ProStage.cards(for: .symbol("checkmark.shield"), inks: dark)
        #expect(cards.count == 1)
        #expect(await ProStage.cards(for: .symbol("checkmark.shield"), inks: light).map(\.id) != cards.map(\.id))
        let ink = ProStage.symbolInk(dark)
        #expect(ink.red > dark.accent.red && ink.red < dark.label.red)
        #expect(ProStage.symbolInk(light).blue < light.accent.blue)
    }

    @Test func aSecondReportOfOneArrivalJoinsTheCelebrationThatRuns() {
        let hero = ProHero(.symbol("sparkles"), inks: dark)
        let first = hero.celebrate() ?? .zero
        let second = hero.celebrate() ?? .zero
        #expect(second <= first)
        #expect(first <= (MidgarHeroView.celebrationWorthWatching ?? .zero))
    }

    @Test func theInksFollowTheSheetsOwnLightOrDark() {
        let inks = ProStage.Inks(UITraitCollection(userInterfaceStyle: .dark))
        #expect(inks != ProStage.Inks(UITraitCollection(userInterfaceStyle: .light)))
    }

    // MARK: The tour

    private let listed = ["server.rack", "bolt.badge.clock", "macbook.and.iphone", "arrow.triangle.branch"]

    private func tour(_ symbols: [String], leading: ProStage.Benefit? = nil, machines count: Int = 1) -> ProStage.Tour? {
        guard case .tour(let tour) = ProStage.tour(of: symbols, leading: leading, machines: machines(count)) else { return nil }
        return tour
    }

    @Test func everyPerkTheSheetListsHasACardNamedAfterIt() {
        let perks = ProPersonalDetails.perks(ProPersonalDetails.Facts(), liveActivities: true, cloudPictures: false)
        #expect(perks.map { ProStage.Benefit(perkSymbol: $0.symbol) } == [.steering, .servers, .activities, .avatars, .devices, .delegate])
        let withCloud = ProOffer.perks(liveActivities: true, cloudPictures: true)
        #expect(withCloud.compactMap { ProStage.Benefit(perkSymbol: $0.symbol) } == ProStage.Benefit.allCases)
        #expect(ProStage.Benefit(perkSymbol: "sparkles") == nil)
        #expect(Set(ProStage.Benefit.allCases.map(\.rawValue)).count == ProStage.Benefit.allCases.count)
    }

    @Test func theTourHangsItsCardsInTheOrderOfTheList() throws {
        let tour = try #require(tour(listed))
        #expect(tour.stops == [.servers, .activities, .devices, .delegate])
        #expect(ProStage.look(dark, for: .tour(tour)).arrangement == .fan)
    }

    @Test func aGatesOwnCardLeadsAndTheOthersKeepTheirNeighbours() throws {
        #expect(try #require(tour(listed, leading: .delegate)).stops == [.delegate, .servers, .activities, .devices])
        #expect(try #require(tour(listed, leading: .activities)).stops == [.activities, .devices, .delegate, .servers])
        #expect(try #require(tour(listed, leading: .steering)).stops == [.servers, .activities, .devices, .delegate])
    }

    @Test func aListWithNothingToTourFallsBackToTheMachines() {
        #expect(ProStage.tour(of: ["sparkles"], leading: nil, machines: machines(2)) == .machines(machines(2)))
        #expect(ProStage.tour(of: [], leading: .delegate, machines: []) == .symbol(ProStage.proSymbol))
    }

    @Test func everyTourCardIsPaintedAndItsIdNamesItsBenefit() async throws {
        let tour = try #require(tour(["paperplane"] + listed, machines: 2))
        let cards = await ProStage.cards(for: .tour(tour), inks: dark)
        #expect(cards.map { ProStage.Benefit(cardID: $0.id) } == [.steering, .servers, .activities, .devices, .delegate])
        #expect(Set(cards.map(\.id)).count == 5)
        #expect(await ProStage.cards(for: .tour(tour), inks: dark).map(\.id) == cards.map(\.id))
        #expect(await ProStage.cards(for: .tour(tour), inks: light).map(\.id) != cards.map(\.id))
        var renamed = tour
        renamed.machines[0].name = "forge"
        #expect(await ProStage.cards(for: .tour(renamed), inks: dark).map(\.id) != cards.map(\.id))
        #expect(ProStage.Benefit(cardID: "nonsense|x") == nil)
    }

    @Test func aTourCardIsDrawnOnTheThemesSurfaceAndAScreenOnADeeperOne() throws {
        let list = try #require(ProTourCards.card(for: .servers, machines: machines(1), inks: dark))
        #expect(list.width == 400 && list.height == 500)
        #expect(try pixel(of: list, x: 4, fromTop: 496) == [0x2C, 0x2C, 0x2E])
        let lockScreen = try #require(ProTourCards.card(for: .activities, machines: [], inks: dark))
        #expect(lockScreen.height > lockScreen.width)
        #expect(try pixel(of: lockScreen, x: 4, fromTop: 596)[0] < 0x2C)
        let deep = ProTourCards.deepened(light)
        #expect(deep.red < light.surface.red && deep.red > 0.9)
    }

    @Test func theAvatarsCardIsPaintedWithSculpturesOnItsFirstShowing() throws {
        let painted = try #require(ProTourCards.card(for: .cloud, machines: [], inks: dark))
        #expect(painted.height > painted.width)
        let card = try #require(ProTourCards.card(for: .avatars, machines: [], inks: dark))
        #expect(card.width == 400 && card.height == 500)
        let plate = try pixel(of: card, x: 40, fromTop: 480), face = try pixel(of: card, x: 110, fromTop: 95)
        #expect(plate != face)
    }

    @Test func theCaptionNamesTheCardInFrontAndTheOneAfterIt() {
        let stops = [
            ProTourCaption.Stop(benefit: .servers, symbol: "server.rack", text: "Servers"),
            ProTourCaption.Stop(benefit: .delegate, symbol: "arrow.triangle.branch", text: "Delegate"),
        ]
        let caption = ProTourCaption(stops: stops)
        #expect(caption.accessibilityLabel == "Servers")
        #expect(caption.following == .delegate)
        caption.show(.delegate)
        #expect(caption.accessibilityLabel == "Delegate")
        #expect(caption.accessibilityValue == "2/2")
        #expect(caption.following == .servers)
        caption.show(.activities)
        #expect(caption.accessibilityLabel == "Delegate")
    }

    private func pixel(of image: CGImage, x: Int, fromTop y: Int) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try #require(
            CGContext(
                data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let origin = CGPoint(x: -CGFloat(x), y: -CGFloat(image.height - 1 - y))
        context.draw(image, in: CGRect(origin: origin, size: CGSize(width: image.width, height: image.height)))
        return Array(bytes.prefix(3))
    }
}
