import CoreGraphics
import CoreText
import Foundation
import MidgarStage
import TailscodeCore

#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// How Tailscode's Pro screens look on the stage every Midgar app shares (`MidgarHeroView`): an aurora in the theme's
/// own colours behind the machines this copy has saved, each a card with the mark of the agent it runs over the name
/// it goes by. Both are on the device already, so the hero never waits for a network. A gate hangs its own symbol
/// alone, as does a copy with no machine saved yet. The iPhone's sheet hangs a tour of Pro instead, a card for each
/// thing Pro adds (`ProStage.Tour`).
enum ProStage {
    /// The theme's colours as the screen wears them now. They light the stage and paint its cards.
    struct Inks: Sendable, Hashable {
        var accent: MidgarHeroColor
        var info: MidgarHeroColor
        var special: MidgarHeroColor
        var surface: MidgarHeroColor
        var label: MidgarHeroColor
    }

    /// One saved machine as the stage shows it: its agent's mark and colour, and its name.
    struct Machine: Sendable, Hashable {
        var id: String
        var name: String
        var symbol: String
        var tint: MidgarHeroColor
    }

    /// What hangs in the light.
    enum Subject: Sendable, Hashable {
        /// The person's machines as a hand of cards, `handSize` at most.
        case machines([Machine])
        /// One symbol alone: what a gate stands for, or Pro itself before a machine is saved.
        case symbol(String)
        /// A card for each thing Pro adds, in the order the screen lists them.
        case tour(Tour)
    }

    /// The hero's height: room for the hand and its light, with the headline and the first perks still on a half sheet.
    static let height: CGFloat = 148

    /// The symbol Pro goes by where nothing more telling can be shown.
    static let proSymbol = "sparkles"

    /// The most machines a hand holds, which is as many as `fan` spreads.
    static let handSize = 5

    /// - Parameter symbol: the symbol of the gate that opened the screen, which leads over the machines; nil when the
    ///   person opened it themselves.
    static func subject(gate symbol: String?, machines: [Machine]) -> Subject {
        if let symbol { return .symbol(symbol) }
        return machines.isEmpty ? .symbol(proSymbol) : .machines(Array(machines.prefix(handSize)))
    }

    static func look(_ inks: Inks, for subject: Subject) -> MidgarHeroLook {
        let arrangement: MidgarHeroLook.Arrangement
        let cardHeight: Double
        switch subject {
        case .machines(let hand):
            arrangement = hand.count > 1 ? .fan : .spotlight
            cardHeight = tileHeight
        case .symbol:
            arrangement = .spotlight
            cardHeight = symbolHeight
        case .tour(let tour):
            arrangement = tour.stops.count > 1 ? .fan : .spotlight
            cardHeight = tourCardHeight
        }
        return MidgarHeroLook(
            atmosphere: .aurora,
            palette: [inks.accent, inks.info, inks.special, inks.accent],
            motes: .stars,
            moteCount: starCount,
            arrangement: arrangement,
            cardHeight: cardHeight)
    }

    /// The look of the iPhone sidebar's stage, which a reader passes on the way to a session rather than opens to
    /// read: the sidebar's rain in the theme's colours raised to full brightness, so it moves at a glance on the
    /// sidebar's dark ground, and the cards a little smaller to give the light room.
    /// - Parameter ultracode: how many chats run at ultracode now, whose share of the streams falls in its rainbow.
    static func sidebarLook(_ inks: Inks, for subject: Subject, ultracode: Int = 0) -> MidgarHeroLook {
        var look = rained(look(inks, for: subject), ultracode: ultracode)
        if case .tour = subject { look.cardHeight = sidebarTourCardHeight }
        return look
    }

    /// The light behind the sidebar of a copy that owns Pro: the sidebar's rain in the theme's colours raised to full
    /// brightness, rising from the foot.
    /// - Parameter ultracode: how many chats run at ultracode now, whose share of the streams falls in its rainbow.
    static func floorLook(_ inks: Inks, ultracode: Int = 0) -> MidgarHeroLook {
        rained(look(inks, for: .symbol(proSymbol)), ultracode: ultracode)
    }

    /// `look` as the sidebar's rain: glyphs falling in the theme's colours raised to full brightness, nothing drifting
    /// through them, and for every chat at ultracode a larger share of the streams falling in its rainbow
    /// (`ultracodeShare`).
    static func rained(_ look: MidgarHeroLook, ultracode: Int) -> MidgarHeroLook {
        var look = look
        look.atmosphere = .rain
        look.palette = look.palette.map(lit)
        look.motes = .none
        look.moteCount = 0
        look.glints = ultracodeGlints
        look.glintShare = ultracodeShare(ultracode)
        return look
    }

    /// The share of the rain's streams that falls in ultracode's rainbow while `chats` run at it: a quarter for one,
    /// a tenth more for each after it, and never more than half, so the theme's own rain still leads.
    static func ultracodeShare(_ chats: Int) -> Double {
        guard chats > 0 else { return 0 }
        return min(firstUltracodeShare + Double(chats - 1) * nextUltracodeShare, mostUltracodeShare)
    }

    /// Ultracode's rainbow, each colour once: the shared stops end where they began, and the rain cycles them itself.
    static let ultracodeGlints = Ultracode.rainbowStops.dropLast().map { MidgarHeroColor(red: $0.red, green: $0.green, blue: $0.blue) }

    /// `ink` at full brightness with its hue and saturation kept, then a quarter of the way to white.
    static func lit(_ ink: MidgarHeroColor) -> MidgarHeroColor {
        let peak = max(ink.red, ink.green, ink.blue, 0.001)
        let raise = { (part: Double) in min(part / peak, 1) * (1 - litLift) + litLift }
        return MidgarHeroColor(red: raise(ink.red), green: raise(ink.green), blue: raise(ink.blue))
    }

    /// The cards for `subject`, drawn off the main thread. Each one's id carries everything it was drawn from, so a
    /// hero keeps the cards it has until a machine or the theme changes.
    @concurrent
    static func cards(for subject: Subject, inks: Inks) async -> [MidgarHeroCard] {
        switch subject {
        case .machines(let hand):
            return hand.compactMap { machine in
                tile(for: machine, inks: inks).map {
                    MidgarHeroCard(id: cardID(of: machine, inks: inks), image: $0, corner: tileCorner)
                }
            }
        case .symbol(let name):
            let ink = symbolInk(inks)
            guard let drawn = glyph(name, color: ink, pointSize: symbolPointSize) else { return [] }
            return [MidgarHeroCard(id: "symbol.\(name).\(hex(ink))", image: drawn, corner: 0, isCutout: true)]
        case .tour(let tour):
            return ProTourCards.cards(for: tour, inks: inks)
        }
    }

    /// Compiles the hero's pipelines a moment after launch, off the main thread, so the first Pro screen opens on a
    /// stage that is ready. A copy that sells nothing or holds Pro already seldom opens one, and compiles when it does.
    static func prepare(sellsPro: Bool, isPro: Bool) {
        guard sellsPro, !isPro else { return }
        MidgarHeroRenderer.prepare()
    }

    /// One machine's card: the theme's raised surface with its agent's colour falling from the top, the agent's mark
    /// in that colour, and the machine's name under it.
    static func tile(for machine: Machine, inks: Inks) -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: Int(tileSize.width), height: Int(tileSize.height), bitsPerComponent: 8,
                bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(color(inks.surface))
        context.fill(CGRect(origin: .zero, size: tileSize))
        wash(context, with: machine.tint)
        if let mark = glyph(machine.symbol, color: machine.tint, pointSize: markPointSize) {
            context.draw(mark, in: fitted(CGSize(width: mark.width, height: mark.height), in: markBox))
        }
        write(machine.name, in: inks.label, on: context)
        return context.makeImage()
    }

    /// The accent halfway to the label's ink, which stands out of an aurora made of the accent itself: lighter on a
    /// dark theme, deeper on a light one.
    static func symbolInk(_ inks: Inks) -> MidgarHeroColor {
        MidgarHeroColor(
            red: (inks.accent.red + inks.label.red) / 2, green: (inks.accent.green + inks.label.green) / 2,
            blue: (inks.accent.blue + inks.label.blue) / 2)
    }

    private static func cardID(of machine: Machine, inks: Inks) -> String {
        [machine.id, machine.name, machine.symbol, hex(machine.tint), hex(inks.surface), hex(inks.label)]
            .joined(separator: "|")
    }

    private static func wash(_ context: CGContext, with tint: MidgarHeroColor) {
        let colors = [color(tint, alpha: washStrength), color(tint, alpha: 0)] as CFArray
        guard let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) else { return }
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: tileSize.height), end: CGPoint(x: 0, y: washEnd), options: [])
    }

    /// Sets `name` on one centred line, at the largest of `nameSizes` that fits and cut short at the smallest.
    private static func write(_ name: String, in ink: MidgarHeroColor, on context: CGContext) {
        let room = tileSize.width - 2 * nameMargin
        var line = nameLine(name, size: nameSizes[0], ink: ink)
        for size in nameSizes.dropFirst() where width(of: line) > room {
            line = nameLine(name, size: size, ink: ink)
        }
        if width(of: line) > room, let smallest = nameSizes.last {
            line = CTLineCreateTruncatedLine(line, room, .end, nameLine("…", size: smallest, ink: ink)) ?? line
        }
        context.textPosition = CGPoint(x: (tileSize.width - width(of: line)) / 2, y: nameBaseline)
        CTLineDraw(line, context)
    }

    static func nameLine(_ text: String, size: CGFloat, ink: MidgarHeroColor) -> CTLine {
        let font =
            CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(ink),
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    static func width(of line: CTLine) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// An SF Symbol in one colour on a clear ground, two pixels to the point.
    static func glyph(_ name: String, color ink: MidgarHeroColor, pointSize: CGFloat) -> CGImage? {
        #if canImport(UIKit)
            let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            let tint = UIColor(red: ink.red, green: ink.green, blue: ink.blue, alpha: 1)
            guard
                let symbol = UIImage(systemName: name, withConfiguration: configuration)?
                    .withTintColor(tint, renderingMode: .alwaysOriginal)
            else { return nil }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = false
            let renderer = UIGraphicsImageRenderer(size: symbol.size, format: format)
            return renderer.image { _ in symbol.draw(at: .zero) }.cgImage
        #elseif canImport(AppKit)
            let tint = NSColor(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: 1)
            let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [tint]))
            guard
                let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                    .withSymbolConfiguration(configuration)
            else { return nil }
            var frame = CGRect(x: 0, y: 0, width: symbol.size.width * 2, height: symbol.size.height * 2)
            return symbol.cgImage(forProposedRect: &frame, context: nil, hints: nil)
        #endif
    }

    static func fitted(_ size: CGSize, in box: CGRect) -> CGRect {
        let scale = min(box.width / size.width, box.height / size.height)
        let fit = CGSize(width: size.width * scale, height: size.height * scale)
        return CGRect(x: box.midX - fit.width / 2, y: box.midY - fit.height / 2, width: fit.width, height: fit.height)
    }

    static func color(_ ink: MidgarHeroColor, alpha: CGFloat = 1) -> CGColor {
        let parts = [CGFloat(ink.red), CGFloat(ink.green), CGFloat(ink.blue), alpha]
        return CGColor(colorSpace: colorSpace, components: parts) ?? CGColor(gray: 0.5, alpha: alpha)
    }

    static func hex(_ ink: MidgarHeroColor) -> String {
        [ink.red, ink.green, ink.blue]
            .map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }
            .joined()
    }

    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let starCount = 40
    private static let tileHeight = 0.74
    private static let symbolHeight = 0.56
    private static let tourCardHeight = 0.9
    private static let sidebarTourCardHeight = 0.74
    private static let firstUltracodeShare = 0.25
    private static let nextUltracodeShare = 0.1
    private static let mostUltracodeShare = 0.5
    private static let litLift = 0.25
    private static let symbolPointSize: CGFloat = 220
    private static let tileSize = CGSize(width: 400, height: 500)
    private static let tileCorner = 0.09
    private static let washStrength: CGFloat = 0.42
    private static let washEnd: CGFloat = 130
    private static let markPointSize: CGFloat = 110
    private static let markBox = CGRect(x: 90, y: 200, width: 220, height: 210)
    private static let nameSizes: [CGFloat] = [62, 52, 44]
    private static let nameMargin: CGFloat = 30
    private static let nameBaseline: CGFloat = 84
}
