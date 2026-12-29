import CoreGraphics
import Foundation
import MidgarStage
import TailscodeCore

/// Paints the cards of the Pro tour, one for each thing Pro adds, in the shape that thing takes: the session list
/// with every machine in it, a Lock Screen that keeps a Live Activity for every running turn, a Mac and an iPhone
/// that one purchase covers, a picture the cloud painted, the avatars of a pack, a task handed down to a local and a cloud tier and checked on its way back, and a
/// session answered from the phone. A card carries no words of its own, only the names of the person's machines,
/// marks and bars where words would stand, so it reads the same in every language.
enum ProTourCards {
    static func cards(for tour: ProStage.Tour, inks: ProStage.Inks) -> [MidgarHeroCard] {
        let signature = signature(of: tour.machines, inks: inks)
        return tour.stops.compactMap { benefit in
            card(for: benefit, machines: tour.machines, inks: inks).map {
                MidgarHeroCard(id: benefit.cardID(drawnFrom: signature), image: $0, corner: corner)
            }
        }
    }

    static func card(for benefit: ProStage.Benefit, machines: [ProStage.Machine], inks: ProStage.Inks) -> CGImage? {
        switch benefit {
        case .steering: steering(inks)
        case .servers: servers(machines, inks)
        case .activities: activities(machines, inks)
        case .cloud: cloud(inks)
        case .avatars: avatars(inks)
        case .devices: devices(inks)
        case .delegate: delegate(inks)
        }
    }

    /// Everything a card is drawn from, so a card's id changes when the theme or a machine does.
    private static func signature(of machines: [ProStage.Machine], inks: ProStage.Inks) -> String {
        let theme = [inks.accent, inks.info, inks.special, inks.surface, inks.label].map(ProStage.hex)
        let saved = machines.map { [$0.id, $0.name, $0.symbol, ProStage.hex($0.tint)].joined(separator: ":") }
        return (theme + saved).joined(separator: ",")
    }

    // MARK: The cards

    /// The session list: the person's own machines first, then the rows Pro would fill.
    private static func servers(_ machines: [ProStage.Machine], _ inks: ProStage.Inks) -> CGImage? {
        guard let canvas = ProCanvas(upright, ground: inks.surface) else { return nil }
        canvas.wash(with: inks.accent, strength: washStrength, reaching: 300)
        for row in 0..<4 {
            let top = 30 + CGFloat(row) * 112
            canvas.fill(canvas.box(26, top, 348, 98), radius: 26, with: inks.label, alpha: plateStrength)
            let mark = canvas.box(46, top + 22, 54, 54)
            if row < machines.count {
                canvas.glyph(machines[row].symbol, in: mark, ink: machines[row].tint)
                canvas.write(machines[row].name, size: 38, ink: inks.label, in: canvas.box(118, top, 196, 98))
                canvas.fill(canvas.box(332, top + 40, 18, 18), radius: 9, with: inks.accent)
            } else {
                canvas.glyph("plus.circle.fill", in: mark, ink: inks.accent)
                canvas.fill(canvas.box(118, top + 40, wordWidths[row], 18), radius: 9, with: inks.label, alpha: wordStrength)
            }
        }
        return canvas.image
    }

    /// A Lock Screen with a Live Activity for each of three running turns.
    private static func activities(_ machines: [ProStage.Machine], _ inks: ProStage.Inks) -> CGImage? {
        guard let canvas = ProCanvas(CGSize(width: 360, height: 600), ground: deepened(inks)) else { return nil }
        canvas.wash(with: inks.special, strength: 0.5, reaching: 430)
        canvas.glyph("lock.fill", in: canvas.box(164, 30, 32, 32), ink: inks.label, alpha: 0.9)
        canvas.write("9:41", size: 104, isBold: false, ink: inks.label, in: canvas.box(0, 70, 360, 120), isCentred: true)
        let tints = [inks.accent, inks.info, inks.special]
        let done: [CGFloat] = [0.7, 0.35, 0.9]
        for turn in 0..<3 {
            let top = 228 + CGFloat(turn) * 122
            let machine = machines.isEmpty ? nil : machines[turn % machines.count]
            let tint = machine?.tint ?? tints[turn]
            canvas.fill(canvas.box(18, top, 324, 108), radius: 30, with: inks.label, alpha: 0.14)
            canvas.glyph(machine?.symbol ?? ProStage.proSymbol, in: canvas.box(38, top + 28, 52, 52), ink: tint)
            canvas.fill(canvas.box(108, top + 26, wordWidths[turn], 16), radius: 8, with: inks.label, alpha: 0.8)
            canvas.fill(canvas.box(108, top + 64, 204, 12), radius: 6, with: inks.label, alpha: 0.18)
            canvas.fill(canvas.box(108, top + 64, 204 * done[turn], 12), radius: 6, with: tint)
        }
        return canvas.image
    }

    /// A picture the cloud painted, and under it how many of the month's are left.
    private static func cloud(_ inks: ProStage.Inks) -> CGImage? {
        guard let canvas = ProCanvas(upright, ground: inks.surface) else { return nil }
        canvas.wash(with: inks.special, strength: washStrength, reaching: 320)
        let picture = canvas.box(26, 30, 348, 300)
        canvas.fill(picture, radius: 30, with: deepened(inks))
        canvas.fill(canvas.box(252, 72, 74, 74), radius: 37, with: inks.special)
        canvas.glyph("mountain.2.fill", in: canvas.box(46, 128, 308, 196), ink: inks.info)
        canvas.glyph("sparkles", in: canvas.box(58, 60, 72, 72), ink: inks.accent)
        canvas.outline(picture, radius: 30, with: inks.label, alpha: 0.36, width: 5)
        canvas.fill(canvas.box(26, 350, 348, 120), radius: 30, with: inks.label, alpha: plateStrength)
        canvas.glyph(CloudWords.symbol, in: canvas.box(48, 374, 72, 72), ink: inks.accent)
        canvas.fill(canvas.box(142, 384, wordWidths[0], 16), radius: 8, with: inks.label, alpha: 0.6)
        canvas.fill(canvas.box(142, 420, 204, 14), radius: 7, with: inks.label, alpha: 0.18)
        canvas.fill(canvas.box(142, 420, 142, 14), radius: 7, with: inks.accent)
        return canvas.image
    }

    /// Six avatars out of the packs, each on a plate of its own.
    private static func avatars(_ inks: ProStage.Inks) -> CGImage? {
        guard let canvas = ProCanvas(upright, ground: inks.surface) else { return nil }
        let packs = AvatarPack.allCases, picked = (0..<6).map { packs[$0 % packs.count].cover[$0] }
        canvas.wash(with: inks.special, strength: washStrength, reaching: 340)
        for (place, avatar) in picked.enumerated() {
            let left = 26 + CGFloat(place % 2) * 180
            let top = 24 + CGFloat(place / 2) * 154
            canvas.fill(canvas.box(left, top, 168, 142), radius: 30, with: inks.label, alpha: plateStrength)
            canvas.sculpt(avatar, in: canvas.box(left + 22, top + 9, 124, 124))
        }
        return canvas.image
    }

    /// A Mac and an iPhone, Pro's own mark on both.
    private static func devices(_ inks: ProStage.Inks) -> CGImage? {
        guard let canvas = ProCanvas(CGSize(width: 620, height: 430), ground: inks.surface) else { return nil }
        canvas.wash(with: inks.accent, strength: washStrength, reaching: 280)
        let deep = deepened(inks)
        let lid = canvas.box(40, 44, 404, 280)
        canvas.fill(lid, radius: 22, with: deep)
        canvas.outline(lid, radius: 22, with: inks.label, alpha: 0.42, width: 6)
        for bar in 0..<3 {
            canvas.fill(canvas.box(70, 82 + CGFloat(bar) * 34, 92 - CGFloat(bar) * 16, 14), radius: 7, with: inks.label, alpha: wordStrength)
        }
        canvas.glyph(ProStage.proSymbol, in: canvas.box(196, 122, 124, 124), ink: inks.accent)
        canvas.fill(canvas.box(8, 324, 468, 24), radius: 12, with: mixed(inks.surface, inks.label, 0.42))
        canvas.fill(canvas.box(196, 324, 92, 9), radius: 4.5, with: mixed(inks.surface, inks.label, 0.2))
        let phone = canvas.box(430, 96, 160, 306)
        canvas.fill(phone, radius: 36, with: deep)
        canvas.outline(phone, radius: 36, with: inks.label, alpha: 0.46, width: 6)
        canvas.fill(canvas.box(482, 110, 56, 14), radius: 7, with: inks.label, alpha: 0.2)
        canvas.glyph(ProStage.proSymbol, in: canvas.box(472, 168, 76, 76), ink: inks.accent)
        canvas.fill(canvas.box(458, 284, 104, 12), radius: 6, with: inks.label, alpha: wordStrength)
        canvas.fill(canvas.box(458, 310, 72, 12), radius: 6, with: inks.label, alpha: wordStrength)
        return canvas.image
    }

    /// One task handed down to a machine of the person's own and to a cloud tier, each answer checked.
    private static func delegate(_ inks: ProStage.Inks) -> CGImage? {
        guard let canvas = ProCanvas(upright, ground: inks.surface) else { return nil }
        canvas.wash(with: inks.info, strength: washStrength, reaching: 300)
        canvas.fill(canvas.box(146, 32, 108, 108), radius: 54, with: inks.accent, alpha: 0.24)
        canvas.glyph(ProStage.proSymbol, in: canvas.box(172, 58, 56, 56), ink: inks.accent)
        for tier in [112, 288] as [CGFloat] {
            canvas.stroke([canvas.point(200, 140), canvas.point(200, 198), canvas.point(tier, 262)], with: inks.label, alpha: 0.42, width: 7)
        }
        for (place, tier) in [("desktopcomputer", inks.info), ("cloud", inks.special)].enumerated() {
            let left = 32 + CGFloat(place) * 176
            canvas.fill(canvas.box(left, 270, 160, 198), radius: 30, with: inks.label, alpha: plateStrength)
            canvas.glyph(tier.0, in: canvas.box(left + 42, 298, 76, 76), ink: tier.1)
            canvas.glyph("checkmark.seal.fill", in: canvas.box(left + 56, 396, 48, 48), ink: inks.accent)
        }
        return canvas.image
    }

    /// A session answered from the phone: what the agent said, the approval it waits for, and a message on its way.
    private static func steering(_ inks: ProStage.Inks) -> CGImage? {
        guard let canvas = ProCanvas(upright, ground: inks.surface) else { return nil }
        canvas.wash(with: inks.accent, strength: washStrength, reaching: 300)
        canvas.fill(canvas.box(26, 32, 252, 98), radius: 30, with: inks.label, alpha: 0.1)
        canvas.fill(canvas.box(50, 60, 182, 14), radius: 7, with: inks.label, alpha: 0.32)
        canvas.fill(canvas.box(50, 88, 122, 14), radius: 7, with: inks.label, alpha: 0.32)
        canvas.fill(canvas.box(26, 152, 348, 178), radius: 30, with: inks.label, alpha: plateStrength)
        canvas.glyph("checkmark.shield", in: canvas.box(50, 176, 46, 46), ink: inks.accent)
        canvas.fill(canvas.box(112, 191, 190, 16), radius: 8, with: inks.label, alpha: 0.6)
        canvas.fill(canvas.box(50, 252, 144, 54), radius: 27, with: inks.accent)
        canvas.glyph("checkmark", in: canvas.box(106, 265, 32, 28), ink: onAccent)
        canvas.outline(canvas.box(206, 252, 144, 54), radius: 27, with: inks.label, alpha: 0.36, width: 4)
        canvas.glyph("xmark", in: canvas.box(264, 266, 28, 26), ink: inks.label, alpha: 0.7)
        canvas.fill(canvas.box(196, 346, 178, 40), radius: 20, with: inks.accent, alpha: 0.9)
        canvas.fill(canvas.box(220, 360, 130, 12), radius: 6, with: onAccent, alpha: 0.85)
        canvas.fill(canvas.box(26, 400, 348, 70), radius: 35, with: inks.label, alpha: 0.1)
        canvas.fill(canvas.box(54, 428, 150, 14), radius: 7, with: inks.label, alpha: 0.32)
        canvas.fill(canvas.box(308, 408, 54, 54), radius: 27, with: inks.accent)
        canvas.glyph("paperplane.fill", in: canvas.box(321, 421, 28, 28), ink: onAccent)
        return canvas.image
    }

    // MARK: Colours and measures

    /// The ground of a screen drawn on a card: the theme's surface, well darker on a dark theme and a touch darker
    /// on a light one.
    static func deepened(_ inks: ProStage.Inks) -> MidgarHeroColor {
        let isDark = brightness(inks.label) > brightness(inks.surface)
        return mixed(inks.surface, MidgarHeroColor(red: 0, green: 0, blue: 0), isDark ? 0.55 : 0.06)
    }

    private static func mixed(_ from: MidgarHeroColor, _ to: MidgarHeroColor, _ share: Double) -> MidgarHeroColor {
        MidgarHeroColor(
            red: from.red + (to.red - from.red) * share, green: from.green + (to.green - from.green) * share,
            blue: from.blue + (to.blue - from.blue) * share)
    }

    private static func brightness(_ ink: MidgarHeroColor) -> Double {
        0.2126 * ink.red + 0.7152 * ink.green + 0.0722 * ink.blue
    }

    private static let upright = CGSize(width: 400, height: 500)
    private static let corner = 0.09
    private static let onAccent = MidgarHeroColor(red: 1, green: 1, blue: 1)
    private static let washStrength: CGFloat = 0.36
    private static let plateStrength: CGFloat = 0.08
    private static let wordStrength: CGFloat = 0.24
    private static let wordWidths: [CGFloat] = [150, 118, 172, 134]
}
