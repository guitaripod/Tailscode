import CoreGraphics
import MidgarStage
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
