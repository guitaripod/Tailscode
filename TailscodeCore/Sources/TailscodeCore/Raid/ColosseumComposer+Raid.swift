import CodingAgentKit
import Foundation

/// The words of a raid that are set before they are needed, by what they are.
enum RaidWord {
    static func title(_ boss: RaidBoss) -> String { "raid/title/" + boss.rawValue }
    static func epithet(_ boss: RaidBoss) -> String { "raid/epithet/" + boss.rawValue }
    static func attack(_ name: String) -> String { "raid/attack/" + name }
    static func digit(_ figure: Character) -> String { "raid/digit/" + String(figure) }
    static let broken = "raid/break"
    static let victory = "raid/victory"
    static let sealed = "raid/sealed"
    static let calls = "raid/calls"
    static let files = "raid/files"
    static let commands = "raid/commands"
    static let turns = "raid/turns"
    static let time = "raid/time"
}

extension ColosseumLayout {
    /// The most of a screen's height the army's plates take between them, however many they are.
    private static let most = 0.44

    /// The layout of a raid: the headline over it, and at the foot a low plate for each of the army, so all
    /// that is between is the fight's. One that asks for something has its plate laid over the others, as
    /// tall as `asks` says and as wide as the screen.
    static func raid(screen: ColosseumScreen, slots: [Int], asks: (slot: Int, height: Double, text: Double, beside: Bool)? = nil) -> ColosseumLayout {
        guard !screen.isGlimpse else { return raidGlimpse(screen, slots: slots) }
        var layout = make(screen: screen, slots: [], stands: false)
        let safe = ColosseumRect(
            x: screen.insets.left, y: screen.insets.top, width: max(40, screen.width - screen.insets.left - screen.insets.right),
            height: max(40, screen.height - screen.insets.top - screen.insets.bottom))
        let margin = screen.width < 430 ? 10.0 : (screen.width < 900 ? 16 : min(30, screen.width * 0.016)), gap = screen.isShort || screen.isNarrow ? 6.0 : 10
        let text = screen.textScale, foot = safe.maxY - (screen.insets.bottom > 0 ? 4 : (screen.isShort ? 8 : 14))
        layout.stands = ColosseumRect(x: safe.x + margin, y: foot, width: safe.width - margin * 2, height: 0)
        let across = safe.width - margin * 2, isWide = safe.width > safe.height * 1.05, count = slots.count
        guard count > 0 else {
            let wide = min(across, isWide ? 760 : 620), high = min(safe.height * (isWide ? 0.40 : 0.32), 250 * text)
            let cell = ColosseumRect(x: safe.midX - wide / 2, y: foot - high, width: wide, height: high)
            layout.isles = [plate(cell, slot: 0, screen: screen)]
            layout.shore = cell.y
            return layout
        }
        var columns = isWide ? (across / Double(count) < 190 * text && !screen.isShort ? (count + 1) / 2 : count) : (screen.isNarrow ? min(2, count) : min(3, count))
        func rows(_ columns: Int) -> Int { (count + columns - 1) / columns }
        func room(_ columns: Int) -> Double { (safe.height * most - gap * Double(rows(columns) - 1)) / Double(rows(columns)) }
        while !isWide, room(columns) < 42 * text, columns < 3 { columns += 1 }
        let rows = rows(columns), usual = text * (screen.isShort ? 56 : (isWide ? (rows == 1 ? 98 : 74) : (rows == 1 ? 86 : (rows == 2 ? 68 : 56))))
        let high = max(30 * text, min(usual, room(columns)))
        let top = foot - high * Double(rows) - gap * Double(rows - 1)
        layout.isCamp = false
        layout.shore = top
        layout.isles = slots.enumerated().map { index, slot in
            let row = index / columns, inRow = min(columns, count - row * columns), widest = isWide ? 460.0 : .infinity
            let wide = min(widest, (across - gap * Double(inRow - 1)) / Double(inRow)), all = wide * Double(inRow) + gap * Double(inRow - 1)
            let cell = ColosseumRect(
                x: safe.midX - all / 2 + Double(index % columns) * (wide + gap), y: top + Double(row) * (high + gap), width: wide, height: high)
            return plate(cell, slot: slot, screen: screen)
        }
        guard let asks, let index = layout.isles.firstIndex(where: { $0.slot == asks.slot }) else { return layout }
        let wide = min(across, isWide ? 560 * text : across), least = layout.isles[index].cell.height
        let x = isWide ? ColosseumMath.clamp(layout.isles[index].cell.midX - wide / 2, safe.x + margin, safe.maxX - margin - wide) : safe.x + margin
        let tall = max(least, asks.height), single = rows == 1 && (count == 1 || isWide)
        let bottom = single ? foot : top - gap
        if single, isWide, count > 1 {
            let others = layout.isles.indices.filter { $0 != index }, left = across - wide - gap
            guard left / Double(others.count) > 150 * text else {
                layout.isles[index] = question(ColosseumRect(x: x, y: top - gap - tall, width: wide, height: tall), asks, screen: screen)
                return layout
            }
            let each = min(460, (left - gap * Double(others.count - 1)) / Double(others.count))
            let before = others.filter { $0 < index }.count, all = wide + (each + gap) * Double(others.count)
            var at = safe.midX - all / 2
            for other in Array(others.prefix(before)) + [index] + Array(others.dropFirst(before)) {
                let own = other == index ? wide : each
                let cell = ColosseumRect(x: at, y: other == index ? foot - tall : top, width: own, height: other == index ? tall : high)
                layout.isles[other] = other == index ? question(cell, asks, screen: screen) : plate(cell, slot: layout.isles[other].slot, screen: screen)
                at += own + gap
            }
            return layout
        }
        let own = question(ColosseumRect(x: x, y: bottom - tall, width: wide, height: tall), asks, screen: screen)
        guard !isWide else {
            layout.isles[index] = own
            return layout
        }
        let rest = raid(screen: screen, slots: slots.filter { $0 != asks.slot })
        guard !rest.isCamp, let shore = rest.shore else {
            layout.isles[index] = own
            return layout
        }
        layout.isles = rest.isles + [question(ColosseumRect(x: x, y: shore - gap - tall, width: wide, height: tall), asks, screen: screen)]
        return layout
    }

    /// The layout of a raid in a small window: the fight has all of it, and the plates nobody is to read lie under its
    /// foot, in the order the army stands in.
    private static func raidGlimpse(_ screen: ColosseumScreen, slots: [Int]) -> ColosseumLayout {
        let each = screen.width / Double(max(1, slots.count))
        let isles = (slots.isEmpty ? [0] : slots).enumerated().map { index, slot in
            plate(ColosseumRect(x: Double(index) * each, y: screen.height + 24, width: max(1, each), height: 12), slot: slot, screen: screen)
        }
        var layout = ColosseumLayout(screen: screen, header: .zero, stands: .zero, isles: isles, isCamp: slots.isEmpty)
        layout.shore = screen.height - screen.insets.bottom
        return layout
    }

    /// Makes the plate of an empty raid no taller than `height`, on the foot it stands on.
    mutating func lower(to height: Double) {
        guard isCamp, let cell = isles.first?.cell, height < cell.height else { return }
        let low = ColosseumRect(x: cell.x, y: cell.maxY - height.rounded(.up), width: cell.width, height: height.rounded(.up))
        isles = [Self.plate(low, slot: 0, screen: screen)]
        shore = low.y
    }

    private static func question(
        _ cell: ColosseumRect, _ asks: (slot: Int, height: Double, text: Double, beside: Bool), screen: ColosseumScreen
    ) -> Isle {
        var isle = plate(cell, slot: asks.slot, screen: screen)
        isle.text = asks.text
        isle.asksBeside = asks.beside
        isle.isLow = false
        return isle
    }

    /// A plate that is all of its island.
    static func plate(_ cell: ColosseumRect, slot: Int, screen: ColosseumScreen) -> Isle {
        let unit = ColosseumMath.clamp(min(cell.width / 420, cell.height / 120), 0.62, 1.1)
        var isle = Isle(
            slot: slot, cell: cell, slab: cell, plate: cell, columns: [], unit: unit, lawn: 0, size: min(cell.width * 0.4, 120), home: ColosseumPoint(x: cell.midX, y: cell.y),
            facing: 1, seed: 1.7 + Double(slot) * 3.13, text: 0)
        isle.columns = columns(of: cell, unit: unit, screen: screen)
        let first = isle.columns[0]
        isle.isStrip = isle.columns.count == 1 && first.width >= 300 && first.width > first.height * 2.7 && first.height > 60
        isle.text = ColosseumMath.clamp(min(first.width / (isle.isStrip ? 28 : 16), first.height / 5.2), 11, 15) * screen.textScale
        isle.isLow = first.height < isle.text * 5.4
        return isle
    }
}

extension ColosseumComposer {
    /// The page of the hunt, laid out as a raid's is: there is nobody in it who has to be named.
    func hunt(_ brief: ColosseumBrief, at time: Double) -> ColosseumPage { raid(brief, bosses: [], brand: Localized.text("HUNT"), at: time) }

    /// Composes a raid's page: the same words about the same agents as the board has, on plates that leave the
    /// middle of the screen to the fight, and what `bosses` are called, set before any of them comes in.
    func raid(_ brief: ColosseumBrief, bosses: [RaidBoss], brand: String = Localized.text("RAID"), at time: Double) -> ColosseumPage {
        whole(on: brief.screen) { raided(brief, bosses: bosses, brand: brand, at: time) }
    }

    private func raided(_ brief: ColosseumBrief, bosses: [RaidBoss], brand: String, at time: Double) -> ColosseumPage {
        self.brief = brief
        self.time = time
        inks = ColosseumInks(brief.palette)
        seats.seat(brief.wall.tiles.map(\.id), at: time)
        lay(for: brief.screen)
        guard !brief.screen.isGlimpse else { return raidGlimpse() }
        let tiles = Dictionary(brief.wall.tiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }), slots = Array(0..<seats.count)
        var layout = asking(tiles, slots: slots), campWords = 0.0
        if layout.isCamp {
            campWords = campBase(layout.isles[0])
            layout.lower(to: campHeight(layout.isles[0], base: campWords))
        }
        page = ColosseumPage(
            layout: layout, seats: seats, wall: brief.wall, look: brief.look, sheet: (sheet!.width, sheet!.height), sheetTurn: sheetTurn, sheetWipe: sheetWipe)
        header(layout, brand: brand)
        tools(layout)
        if layout.isCamp {
            ground(layout.isles[0], key: "camp", ink: inks.dim)
            camp(layout.isles[0], base: campWords)
        } else {
            for isle in layout.isles {
                guard let id = seats.agent(in: isle.slot), let tile = tiles[id] else { continue }
                ground(isle, key: tile.id, ink: ColosseumInk(brief.palette.ink(for: tile.state)))
                plate(tile, isle)
            }
        }
        if !bosses.isEmpty { names(bosses, layout) }
        page.patches = sheet!.takePatches()
        return page
    }

    /// The page of a raid in a small window, which has no words at all.
    private func raidGlimpse() -> ColosseumPage {
        let layout = ColosseumLayout.raid(screen: brief.screen, slots: Array(0..<seats.count))
        return ColosseumPage(
            layout: layout, seats: seats, wall: brief.wall, look: brief.look, sheet: (sheet!.width, sheet!.height), sheetTurn: sheetTurn, sheetWipe: sheetWipe)
    }

    /// The dark glass a plate's words stand on.
    private func ground(_ isle: ColosseumLayout.Isle, key: String, ink: ColosseumInk) {
        fix(.pane, key: "pane/" + key, slot: isle.slot, rect: isle.plate, ink: ink)
    }

    /// The layout with the plate of whoever has asked the longest grown until all of the question is on it.
    private func asking(_ tiles: [String: WallTile], slots: [Int]) -> ColosseumLayout {
        let plain = ColosseumLayout.raid(screen: brief.screen, slots: slots), text = brief.screen.textScale
        func waited(_ tile: WallTile) -> Int { tile.state == .needsYou(.overdue) ? 2 : (tile.state == .needsYou(.waiting) ? 1 : 0) }
        let asked = slots.compactMap { slot in seats.agent(in: slot).flatMap { tiles[$0] }.map { (slot, $0) } }.filter { $0.1.state.isNeedsYou && $0.1.ask != nil }
        guard let (slot, tile) = asked.max(by: { waited($0.1) < waited($1.1) }) else { return plain }
        let most = max(130 * text, (plain.isles.map(\.cell.maxY).max() ?? 0) - plain.header.maxY - 60) * 0.62
        for (size, beside) in [(14.0, false), (12.5, false), (12.5, true), (11, false), (11, true)] where !beside || brief.screen.width > 480 {
            let trial = ColosseumLayout.raid(screen: brief.screen, slots: slots, asks: (slot, 200, size * text, beside))
            guard let isle = trial.isle(slot), asks(tile) else { break }
            let high = needed(tile, on: isle, text: size * text, beside: beside) + 4
            if high <= most { return ColosseumLayout.raid(screen: brief.screen, slots: slots, asks: (slot, high, size * text, beside)) }
        }
        return ColosseumLayout.raid(screen: brief.screen, slots: slots, asks: (slot, 128 * text, 12.5 * text, false))
    }

    /// What the bosses are called and what they do, and what is said when one falls, each set once.
    private func names(_ bosses: [RaidBoss], _ layout: ColosseumLayout) {
        let screen = brief.screen, text = screen.textScale, sight = RaidSight.make(layout), wide = sight.title.width, white = ColosseumInk(.white)
        func set(_ key: String, _ words: String, _ size: Double, _ weight: ColosseumRun.Weight = .heavy, ink: ColosseumInk? = nil, tracking: Double = 0, width: Double? = nil) {
            var line = ColosseumLine([ColosseumRun(words, ink ?? white, weight)], size: size, width: width ?? wide, tracking: tracking, edged: true)
            for share in [0.86, 0.72, 0.6] where measure(line).cut {
                line = ColosseumLine([ColosseumRun(words, ink ?? white, weight)], size: size * share, width: width ?? wide, tracking: tracking, edged: true)
            }
            page.callouts[key] = sheet?.region(line, at: time)
        }
        let large = (screen.isShort ? 15.0 : (sight.isWide ? 23 : 21)) * text, small = (screen.isShort ? 10.5 : 12.5) * text
        for boss in bosses {
            set(RaidWord.title(boss), boss.title, large, tracking: 0.6)
            set(RaidWord.epithet(boss), boss.epithet, small, .medium, ink: inks.soft)
            for attack in Set(boss.traits.moves(in: 2).map(\.name)) { set(RaidWord.attack(attack), attack, small * 1.12, .semibold) }
        }
        set(RaidWord.broken, Localized.text("BREAK"), large * 1.9, tracking: 5)
        set(RaidWord.victory, Localized.text("VICTORY"), large * 2.0, ink: inks.gold, tracking: 7)
        set(RaidWord.sealed, Localized.text("Sealed until somebody is at work"), small, .medium, ink: inks.soft)
        for (key, words) in [
            (RaidWord.calls, Localized.text("Calls made")), (RaidWord.files, Localized.text("Files changed")), (RaidWord.commands, Localized.text("Commands run")),
            (RaidWord.turns, Localized.text("Turns ended")), (RaidWord.time, Localized.text("Time taken")),
        ] { set(key, words, small, .medium, ink: inks.soft, width: wide * 0.5) }
        for figure in "0123456789:" { set(RaidWord.digit(figure), String(figure), small * 1.5, .semibold, width: 60) }
    }
}
