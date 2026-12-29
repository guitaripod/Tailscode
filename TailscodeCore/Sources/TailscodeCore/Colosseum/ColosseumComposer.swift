import CodingAgentKit
import Foundation

/// The inks words are set in, from the theme's own dark side.
struct ColosseumInks: Sendable, Equatable {
    var palette: WallPalette
    var text: ColosseumInk
    var soft: ColosseumInk
    var dim: ColosseumInk
    var plus: ColosseumInk
    var minus: ColosseumInk
    var gold: ColosseumInk

    init(_ palette: WallPalette) {
        self.palette = palette
        text = ColosseumInk(palette.text)
        soft = ColosseumInk(palette.text.mixed(with: palette.dim, 0.42))
        dim = ColosseumInk(palette.dim.lifted(0.08))
        plus = ColosseumInk(palette.working.mixed(with: WallInk(red: 0.42, green: 0.92, blue: 0.52), 0.62).lifted(0.12))
        minus = ColosseumInk(palette.failed.lifted(0.15))
        gold = ColosseumInk(WallInk(red: 0.93, green: 0.74, blue: 0.42).mixed(with: palette.text, 0.15))
    }
}

/// Everything a page is composed from.
struct ColosseumBrief: Sendable {
    var screen: ColosseumScreen
    var style: ColosseumStyle
    var wall: AgentWall
    var hour: AgentHour?
    var look: ColosseumLook
    var palette: WallPalette
    var now: Date
    var answers: [String: ColosseumAnswer] = [:]
}

/// Sets every word there is to read, on a thread of its own: what each agent is, how it stands,
/// what it is doing and what it has done, as much of it as its plate has room for and never cut
/// in the middle to make room.
final class ColosseumComposer {
    let scribe: any ColosseumScribe
    var sheet: ColosseumSheet?
    private var sheetScreen: ColosseumScreen?
    var sheetTurn = 0
    var sheetWipe = 0
    var seats = ColosseumSeats()
    var page: ColosseumPage!
    var inks: ColosseumInks!
    var brief: ColosseumBrief!
    var time = 0.0

    init(scribe: any ColosseumScribe) { self.scribe = scribe }

    /// Whoever kept the sheet has lost it: the next page starts an empty one and sets everything anew.
    func lose() { sheet = nil }

    private var showsChips: Bool { seats.count > 0 && brief.style.showsStands && !(brief.wall.recent.isEmpty && brief.wall.listed.isEmpty) }

    /// Whether there is a row at the foot. It is kept for as long as the person wants what stands in
    /// it, whoever that is just now, so nobody's island moves because somebody else came back. Where
    /// the stands are down the side it holds only the hour, if the agents can spare the room, and on a
    /// screen with no height to spare the stands share the headline's row.
    private var hasFoot: Bool {
        guard seats.count > 0, !brief.screen.isShort else { return false }
        if brief.screen.gallery.height > 0 { return brief.style.showsHour && seats.count <= 4 }
        return brief.style.showsStands || brief.style.showsHour
    }

    func compose(_ brief: ColosseumBrief, at time: Double) -> ColosseumPage { whole(on: brief.screen) { composed(brief, at: time) } }

    /// What `compose` makes, once more on a whole sheet where the words had no room on the one that began half as high.
    func whole(on screen: ColosseumScreen, _ compose: () -> ColosseumPage) -> ColosseumPage {
        let page = compose()
        guard let short = sheet, short.isShort else { return page }
        let larger = ColosseumSheet(scribe: scribe, screen: screen, isWhole: true)
        guard larger.height > short.height else { return page }
        sheet = larger
        sheetTurn += 1
        sheetWipe += 1
        return compose()
    }

    private func composed(_ brief: ColosseumBrief, at time: Double) -> ColosseumPage {
        self.brief = brief
        self.time = time
        inks = ColosseumInks(brief.palette)
        guard !brief.screen.isGlimpse else { return glimpse() }
        seats.seat(brief.wall.tiles.map(\.id), at: time)
        lay(for: brief.screen)
        var layout = ColosseumLayout.make(
            screen: brief.screen, slots: Array(0..<seats.count), stands: hasFoot)
        let tiles = Dictionary(brief.wall.tiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        layout = layout.giving(asking(tiles, on: layout))
        page = ColosseumPage(
            layout: layout, seats: seats, wall: brief.wall, look: brief.look,
            sheet: (sheet!.width, sheet!.height), sheetTurn: sheetTurn, sheetWipe: sheetWipe)
        header(layout)
        tools(layout)
        if layout.isCamp {
            camp(layout.isles[0])
        } else {
            for isle in layout.isles {
                guard let id = seats.agent(in: isle.slot), let tile = tiles[id] else { continue }
                plate(tile, isle)
            }
        }
        stands(layout)
        gallery(layout)
        callouts(brief.wall, layout)
        page.patches = sheet!.takePatches()
        return page
    }

    /// How wide a small window has to be for any words at all.
    private static let wordy = 200.0

    /// The page of a small window: whoever there is most to see of, and of all the words only what a blow calls out
    /// where there is room for it, which there never is in a strip.
    private func glimpse() -> ColosseumPage {
        let wall = brief.wall.glimpsed(most: ColosseumLayout.glimpsed(brief.screen), staying: seats)
        seats.seat(wall.tiles.map(\.id), at: time)
        lay(for: brief.screen)
        let layout = ColosseumLayout.make(screen: brief.screen, slots: Array(0..<seats.count))
        page = ColosseumPage(
            layout: layout, seats: seats, wall: wall, look: brief.look, sheet: (sheet!.width, sheet!.height), sheetTurn: sheetTurn, sheetWipe: sheetWipe)
        let most = brief.screen.width < Self.wordy || brief.screen.isStrip ? 0 : min(brief.screen.width * 0.6, (layout.isles.first?.cell.width ?? 0) * 1.6)
        for text in most > 0 ? ColosseumWar.callouts(for: wall) : [] {
            let line = Self.callout(text, layout)
            if measure(line).width < most { page.callouts[text] = sheet?.region(line, at: time) }
        }
        page.patches = sheet!.takePatches()
        return page
    }

    /// Readies the sheet for a screen: the one there is when it suits it too, wiped when the screen is
    /// another, so a window can be dragged about without its words being drawn over and over.
    func lay(for screen: ColosseumScreen) {
        defer { sheetScreen = screen }
        if let sheet, sheet.suits(screen) {
            guard sheetScreen != screen else { return }
            sheet.wipe()
        } else {
            sheet = ColosseumSheet(scribe: scribe, screen: screen)
            sheetTurn += 1
        }
        sheetWipe += 1
    }

    @discardableResult
    func put(
        _ line: ColosseumLine, key: String, slot: Int? = nil, x: Double, y: Double, swaps: Bool = false
    ) -> ColosseumMeasure {
        guard let region = sheet?.region(line, at: time) else { return ColosseumMeasure(width: 0, height: 0, lines: 0, cut: false) }
        var at = x
        switch line.alignment {
        case .leading: break
        case .center: at = x + (line.width - region.measure.width) / 2
        case .trailing: at = x + line.width - region.measure.width
        }
        page.inscriptions.append(
            ColosseumInscription(key: key, slot: slot, region: region, x: at, y: y, swaps: swaps))
        return region.measure
    }

    func measure(_ line: ColosseumLine) -> ColosseumMeasure { sheet!.measure(line, at: time) }

    func fix(_ kind: ColosseumFixture.Kind, key: String, slot: Int? = nil, rect: ColosseumRect, ink: ColosseumInk) {
        page.fixtures.append(ColosseumFixture(key: key, slot: slot, kind: kind, rect: rect, ink: ink))
    }

    func header(_ layout: ColosseumLayout, brand name: String = ColosseumComposer.brand) {
        let box = layout.header
        let screen = layout.screen
        let wall = brief.wall
        let mood = ColosseumInk(brief.palette.mood(wall.mood, hasFailure: wall.tiles.contains { $0.state == .finished(.failed) }).lifted(0.12))
        let size = (screen.isShort ? 16.0 : (screen.isNarrow ? 21 : 27)) * screen.textScale
        var wide = box.width
        if brief.style.showsClock, !screen.isNarrow {
            let clock = ColosseumLine(
                [ColosseumRun(Self.clock(brief.now), inks.text, .medium)], size: size * (screen.isShort ? 1 : 1.35),
                width: box.width * 0.4, alignment: .trailing)
            let took = measure(clock)
            put(clock, key: "clock", x: box.maxX - clock.width, y: box.midY - took.height / 2, swaps: true)
            wide -= took.width + 20
        }
        let brand = ColosseumLine(
            [ColosseumRun(name, inks.gold, .semibold)], size: (screen.isShort ? 9.5 : 10.5) * screen.textScale,
            width: wide, tracking: 3)
        let headline = headline(wall.headline, mood, size: size, width: wide - (screen.isShort ? measure(brand).width + 14 : 0))
        if screen.isShort {
            let mark = measure(brand), said = measure(headline)
            put(brand, key: "brand", x: box.x, y: box.midY - mark.height / 2 + 1)
            put(headline, key: "headline", x: box.x + mark.width + 14, y: box.midY - said.height / 2)
            let from = mark.width + said.width + 34
            guard showsChips, screen.gallery.height == 0 else { return }
            return chips(in: ColosseumRect(x: box.x + from, y: box.midY - screen.chip / 2, width: wide - from, height: screen.chip))
        }
        let mark = measure(brand), said = measure(headline)
        let top = box.y + max(0, (box.height - mark.height - said.height - 1) / 2)
        put(brand, key: "brand", x: box.x, y: top)
        if !wall.isCalm, let line = watching(wall, width: wide - mark.width - 14) {
            put(line, key: "watching", x: box.x + mark.width + 12, y: top + (mark.height - measure(line).height) / 2)
        }
        put(headline, key: "headline", x: box.x, y: top + mark.height + 1)
    }

    /// The headline as it can be read whole: all of it, a little smaller, or only its last words, which
    /// are the ones that ask for the person.
    private func headline(_ words: String, _ ink: ColosseumInk, size: Double, width: Double) -> ColosseumLine {
        func line(_ words: String, _ size: Double) -> ColosseumLine { ColosseumLine([ColosseumRun(words, ink, .semibold)], size: size, width: width) }
        let last = words.components(separatedBy: " \u{00B7} ").last ?? words
        return [line(words, size), line(words, size * 0.8), line(last, size)].first { !measure($0).cut } ?? line(last, size * 0.8)
    }

    /// The client's own buttons, where a hand looks for them.
    func tools(_ layout: ColosseumLayout) {
        for (n, kind) in layout.screen.tools.enumerated() {
            let rect = layout.tool(n)
            fix(.tool(kind), key: "tool/" + kind.word, rect: rect, ink: inks.text)
            page.controls.append(
                ColosseumControl(kind: kind, agent: "", rect: rect, label: kind.title, value: ""))
        }
    }

    /// What is being watched, as much of it as can be said without being cut; nil when none of it can.
    private func watching(_ wall: AgentWall, width: Double) -> ColosseumLine? {
        let parts = [wall.watchLine, wall.subagentsLine].compactMap { $0 }
        let short = String(wall.watchLine.prefix { $0 != "\u{00B7}" }).trimmingCharacters(in: .whitespaces)
        for words in [parts.joined(separator: " \u{00B7} "), wall.watchLine, short, wall.subagentsLine ?? ""] where !words.isEmpty {
            let line = ColosseumLine([ColosseumRun(words, inks.soft)], size: 12.5 * brief.screen.textScale, width: width)
            if width > 40, !measure(line).cut { return line }
        }
        return nil
    }

    static let brand = "COLOSSEUM"

    private static func clock(_ now: Date) -> String {
        FormatterShelf.shared.string(from: now, template: "jmm", calendar: .current, locale: .current)
    }

    /// The empty Colosseum's one plate: what the last hour held, and everybody who came back from it,
    /// each a way into its chat.
    func camp(_ isle: ColosseumLayout.Isle, base given: Double? = nil) {
        let inner = campRoom(isle), base = given ?? campBase(isle)
        var y = inner.y
        if let calm = brief.wall.calm {
            let line = ColosseumLine([ColosseumRun(calm.line, inks.text, .medium)], size: base * 1.12, width: inner.width, lines: 2)
            y += put(line, key: "camp/line", slot: isle.slot, x: inner.x, y: y).height + base * 0.5
        }
        if brief.style.showsHour, let hour = brief.hour, inner.maxY - y > base * 1.2 {
            let high = max(6, base * 0.42)
            fix(.hour(WallRibbon.read(hour, now: brief.now)), key: "camp/hour", slot: isle.slot,
                rect: ColosseumRect(x: inner.x, y: y, width: inner.width, height: high), ink: inks.dim)
            y += high + base * 0.8
        }
        guard brief.style.showsStands else { return }
        let count = Double(brief.wall.recent.count), least = base * 1.55
        let across = inner.width >= 620 * brief.screen.textScale && y + count * least > inner.maxY + base * 0.4 ? 2 : 1
        let gap = base * 1.8, wide = (inner.width - gap * Double(across - 1)) / Double(across)
        let row = ColosseumMath.clamp((inner.maxY - y) / max(1, (count / Double(across)).rounded(.up)), least, base * (brief.screen.touch ? 2.5 : 1.9))
        for (n, chip) in brief.wall.recent.enumerated() {
            let rect = ColosseumRect(x: inner.x + Double(n % across) * (wide + gap), y: y + Double(n / across) * row, width: wide, height: row)
            guard rect.maxY <= inner.maxY + base * 0.4 else { return }
            came(chip, in: rect, base: base, slot: isle.slot)
        }
    }

    private func campRoom(_ isle: ColosseumLayout.Isle) -> ColosseumRect { isle.plate.inset(max(10, 16 * isle.unit), max(8, 12 * isle.unit)) }

    /// The size the words of an empty plate are set in.
    func campBase(_ isle: ColosseumLayout.Isle) -> Double {
        let inner = campRoom(isle)
        return ColosseumMath.clamp(min(inner.width / 24, inner.height / 10.5), 11.5, 19) * brief.screen.textScale
    }

    /// How tall an empty plate has to be for all that would be written on it, at most as tall as it is.
    func campHeight(_ isle: ColosseumLayout.Isle, base: Double) -> Double {
        let inner = campRoom(isle), edge = isle.plate.height - inner.height
        var high = 0.0
        if let calm = brief.wall.calm {
            high += measure(ColosseumLine([ColosseumRun(calm.line, inks.text, .medium)], size: base * 1.12, width: inner.width, lines: 2)).height + base * 0.5
        }
        if brief.style.showsHour, brief.hour != nil { high += max(6, base * 0.42) + base * 0.8 }
        if brief.style.showsStands { high += Double(brief.wall.recent.count) * base * (brief.screen.touch ? 2.5 : 1.9) }
        return min(isle.plate.height, max(base * 2, high) + edge)
    }

    /// One that is back at the camp: how it ended, what it was, and how long ago.
    private func came(_ chip: WallChip, in rect: ColosseumRect, base: Double, slot: Int) {
        let key = "camp/" + chip.id, mark = base * 0.86, ink = Self.ink(chip.outcome, inks)
        let age = chip.at.map { Elapsed.age(max(0, brief.now.timeIntervalSince($0))) } ?? ""
        let when = ColosseumLine([ColosseumRun(age, inks.dim, .medium)], size: base * 0.94, width: base * 4, alignment: .trailing)
        let took = measure(when)
        let line = ColosseumLine(
            [ColosseumRun(chip.title, chip.unread ? inks.text : inks.soft, .medium), ColosseumRun("  " + chip.words, inks.dim)], size: base,
            width: rect.width - mark - base * 0.6 - took.width - base)
        fix(.glyph(ColosseumGlyph(chip.outcome)), key: key + "/mark", slot: slot,
            rect: ColosseumRect(x: rect.x, y: rect.midY - mark / 2, width: mark, height: mark), ink: ink)
        put(line, key: key + "/words", slot: slot, x: rect.x + mark + base * 0.6, y: rect.midY - measure(line).height / 2)
        put(when, key: key + "/age", slot: slot, x: rect.maxX - when.width, y: rect.midY - took.height / 2, swaps: true)
        page.controls.append(
            ColosseumControl(kind: .chip, agent: chip.id, rect: rect, label: chip.title, value: [chip.words, age].filter { !$0.isEmpty }.joined(separator: ", ")))
    }

    /// The row at the foot: whoever is in the stands, and the hour at its end or in their place.
    private func stands(_ layout: ColosseumLayout) {
        var box = layout.stands
        let screen = layout.screen, seated = showsChips && screen.gallery.height == 0
        guard box.height > 0 else { return }
        if brief.style.showsHour, let hour = brief.hour, screen.isWide || !seated {
            let label = ColosseumLine([ColosseumRun(Localized.text("Last hour"), inks.dim, .medium)], size: 11 * screen.textScale, width: 160)
            let took = measure(label)
            let wide = screen.isWide ? min(240, box.width * 0.22) : box.width - took.width - 10
            put(label, key: "hour/label", x: box.maxX - wide - 10 - took.width, y: box.midY - took.height / 2)
            fix(.hour(WallRibbon.read(hour, now: brief.now)), key: "hour",
                rect: ColosseumRect(x: box.maxX - wide, y: box.midY - 3, width: wide, height: 6), ink: inks.dim)
            box.width -= wide + took.width + 28
        }
        if seated { chips(in: box) }
    }

    /// The stands in a row, as many of them as fit whole, and how many more there are. What each is at,
    /// or when it came back, is said where that costs nobody their place.
    private func chips(in box: ColosseumRect) {
        let screen = brief.screen, size = 12 * screen.textScale, pad = 9.0, mark = size * 0.95
        let chips = brief.wall.listed + brief.wall.recent
        let most = max(40, min(screen.isNarrow ? 170 : 240, box.width - pad * 3 - mark))
        func words(_ chip: WallChip, told: Bool) -> ColosseumLine {
            let tail = chip.outcome == nil ? Self.doing(chip) : (age(of: chip) ?? "")
            let name = ColosseumRun(chip.title, chip.unread ? inks.text : inks.soft, .medium)
            return ColosseumLine(told && !tail.isEmpty ? [name, ColosseumRun("  " + tail, inks.dim)] : [name], size: size, width: most)
        }
        func width(_ line: ColosseumLine) -> Double { measure(line).width + mark + pad * 2 + 6 }
        let told = chips.reduce(-8) { $0 + width(words($1, told: true)) + 8 } <= box.width
        var x = box.x
        for (index, chip) in chips.enumerated() {
            let line = words(chip, told: told), wide = width(line)
            guard x + wide <= box.maxX + 0.5 else {
                let more = ColosseumLine(
                    [ColosseumRun("+\(chips.count - index + brief.wall.listedOverflow)", inks.dim, .medium)], size: size, width: 60)
                let took = measure(more)
                if x + took.width <= box.maxX { put(more, key: "stands/more", x: x + 2, y: box.midY - took.height / 2, swaps: true) }
                return
            }
            let rect = ColosseumRect(x: x, y: box.y, width: wide, height: box.height), ink = Self.ink(chip.outcome, inks)
            fix(.chip, key: "chip/" + chip.id, rect: rect, ink: ink)
            fix(.glyph(ColosseumGlyph(chip.outcome)), key: "chip/" + chip.id + "/mark",
                rect: ColosseumRect(x: x + pad, y: box.midY - mark / 2, width: mark, height: mark), ink: ink)
            put(line, key: "chip/" + chip.id + "/words", x: x + pad + mark + 6, y: box.midY - measure(line).height / 2, swaps: true)
            press(chip, in: rect, age: age(of: chip))
            x += wide + 8
        }
    }

    /// The stands down the side: a small plate for each, its mark and its age over its name.
    private func gallery(_ layout: ColosseumLayout) {
        let box = layout.screen.gallery
        guard showsChips, box.height > 0 else { return }
        let size = 10.5 * min(1.25, layout.screen.textScale), pad = 7.0, mark = size
        let chips = brief.wall.listed + brief.wall.recent
        var y = box.y
        for (index, chip) in chips.enumerated() {
            let age = age(of: chip)
            let when = ColosseumLine(
                [ColosseumRun(age ?? chip.words, inks.dim, .medium)], size: size * 0.94, width: box.width - pad * 2 - mark - 3, alignment: .trailing)
            let name = ColosseumLine(
                [ColosseumRun(chip.title, chip.unread ? inks.text : inks.soft, .medium)], size: size, width: box.width - pad * 2, lines: 3)
            let took = measure(name), head = size * 1.35, high = pad * 2 + head + took.height - 1
            guard y + high <= box.maxY else {
                let more = ColosseumLine(
                    [ColosseumRun("+\(chips.count - index + brief.wall.listedOverflow)", inks.dim, .medium)], size: size * 1.1, width: box.width, alignment: .center)
                if y + measure(more).height <= box.maxY { put(more, key: "stands/more", x: box.x, y: y, swaps: true) }
                return
            }
            let rect = ColosseumRect(x: box.x, y: y, width: box.width, height: high), ink = Self.ink(chip.outcome, inks)
            fix(.chip, key: "chip/" + chip.id, rect: rect, ink: ink)
            fix(.glyph(ColosseumGlyph(chip.outcome)), key: "chip/" + chip.id + "/mark",
                rect: ColosseumRect(x: rect.x + pad, y: y + pad + (head - mark) / 2 - 1, width: mark, height: mark), ink: ink)
            if !measure(when).cut {
                put(when, key: "chip/" + chip.id + "/age", x: rect.maxX - pad - when.width, y: y + pad + (head - measure(when).height) / 2 - 1, swaps: true)
            }
            put(name, key: "chip/" + chip.id + "/words", x: rect.x + pad, y: y + pad + head - 1, swaps: true)
            press(chip, in: rect, age: age)
            y += high + 6
        }
    }

    /// How long ago one in the stands ended; nil while it still runs.
    private func age(of chip: WallChip) -> String? {
        chip.outcome == nil ? nil : chip.at.map { Elapsed.age(max(0, brief.now.timeIntervalSince($0))) }
    }

    /// What one in the stands is at, and how many it has working for it.
    private static func doing(_ chip: WallChip) -> String {
        [chip.words, WallWorker.count(chip.agents) ?? ""].filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
    }

    private func press(_ chip: WallChip, in rect: ColosseumRect, age: String?) {
        page.controls.append(
            ColosseumControl(kind: .chip, agent: chip.id, rect: rect, label: chip.title, value: [Self.doing(chip), age].compactMap { $0 }.joined(separator: ", ")))
    }

    private static func ink(_ outcome: WallOutcome?, _ inks: ColosseumInks) -> ColosseumInk {
        switch outcome {
        case nil: return ColosseumInk(inks.palette.working.lifted(0.1))
        case .done?: return ColosseumInk(inks.palette.finished.lifted(0.1))
        case .failed?: return ColosseumInk(inks.palette.failed.lifted(0.1))
        case .stopped?, .unknown?: return inks.dim
        }
    }

    private func callouts(_ wall: AgentWall, _ layout: ColosseumLayout) {
        for text in ColosseumWar.callouts(for: wall) {
            let line = Self.callout(text, layout)
            page.callouts[text] = sheet?.region(line, at: time)
        }
    }

    /// Words over the fight are set white with a dark edge and given their colour as they are drawn.
    private static func callout(_ text: String, _ layout: ColosseumLayout) -> ColosseumLine {
        let size = layout.isles.map(\.size).max() ?? 100
        let wide = layout.isles.map(\.cell.width).min() ?? 120
        let white = ColosseumInk(.white)
        return ColosseumLine(
            [ColosseumRun(text, white, .heavy)],
            size: ColosseumMath.clamp(size * 0.15, 12, 26) * layout.screen.textScale, width: max(120, size * 2.6, wide), edged: true)
    }
}

extension ColosseumComposer {
    /// Something a plate can say beyond what its agent is and does.
    private struct Part {
        enum Kind { case steps, squad, plan, said, files, facts }
        struct Row {
            var line: ColosseumLine
            var key: String
            var glyph: (ColosseumGlyph, ColosseumInk)?
            var tail: ColosseumLine?
        }

        var kind: Kind
        var rows: [Row]
        /// The fewest and the most rows it is worth.
        var floor = 1
        var cap = 99
    }

    func plate(_ tile: WallTile, _ isle: ColosseumLayout.Isle) {
        let first = isle.columns[0]
        let base = isle.text
        let state = ColosseumInk(brief.palette.ink(for: tile.state).lifted(0.14))
        let key = tile.id + "/"
        let slot = isle.slot
        let spoken = [tile.statusWord(at: brief.now), tile.words, tile.detail ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        page.controls.append(
            ColosseumControl(kind: .agent, agent: tile.id, rect: isle.cell, label: tile.title, value: spoken))
        if let share = tile.contextShare {
            fix(.health(1 - share), key: key + "health", slot: slot,
                rect: ColosseumRect(x: first.x, y: isle.plate.y - 1, width: isle.columns.last!.maxX - first.x, height: max(3, 3.4 * isle.unit)),
                ink: Self.health(1 - share, inks))
        }
        let whole = isWhole(tile, on: isle)
        let isStrip = isle.isStrip, isLow = isle.isLow, half = first.width * 0.43
        var spare = asks(tile) ? isle.plate.height - needed(tile, on: isle, text: base, beside: isle.asksBeside) : first.height - base * 5.4
        var y = first.y
        y += status(tile, state: state, box: first, y: y, base: base, isle: isle, isWhole: isStrip && !isLow)
        if !isLow {
            let line = title(tile, base: base, in: ColosseumRect(x: first.x, y: y, width: first.width, height: first.maxY - y))
            let took = put(line, key: key + "title", slot: slot, x: first.x, y: y).height
            if line.lines > 1 { spare -= took / 2 }
            y += took
        }
        if !isStrip, let line = who(tile, size: base * 0.88, width: first.width), spare >= measure(line).height,
            asks(tile) || !isCut(tile, by: measure(line).height, base: base, in: ColosseumRect(x: first.x, y: y, width: first.width, height: first.maxY - y)) {
            y += put(line, key: key + "meta", slot: slot, x: first.x, y: y).height
        }
        y += base * (isLow ? 0.16 : 0.34)
        let floor = ask(tile, isle: isle, base: base, whole: whole) ?? first.maxY
        if isle.asksBeside, whole {
            let wide = first.width * Self.besideShare
            _ = saying(tile, box: ColosseumRect(x: first.x, y: y, width: wide, height: first.maxY - y), base: base, slot: slot, key: key, whole: true)
            return
        }
        let offers = offers(
            tile, base: base, width: isStrip ? first.width - half - base * 1.4 : isle.columns.last!.width, single: isle.columns.count == 1)
        let aside = offers.filter { $0.kind != .plan && $0.kind != .facts }
        if isStrip, !tile.state.isNeedsYou, !aside.isEmpty {
            let under = saying(tile, box: ColosseumRect(x: first.x, y: y, width: half, height: floor - y), base: base, slot: slot, key: key) + base * 0.55
            let rest = first.width - half - base * 1.4
            let right = ColosseumRect(x: first.maxX - rest, y: y + base * 0.12, width: rest, height: floor - y - base * 0.12)
            fill([right], with: aside, base: base, slot: slot)
            let sums = self.offers(tile, base: base, width: half, single: true).filter { $0.kind == .plan || $0.kind == .facts }
            return fill([ColosseumRect(x: first.x, y: under, width: half, height: floor - under)], with: sums, base: base, slot: slot)
        }
        if !tile.state.isNeedsYou { y += lull(tile, base: base, in: ColosseumRect(x: first.x, y: y, width: first.width, height: floor - y)) }
        y = saying(tile, box: ColosseumRect(x: first.x, y: y, width: first.width, height: floor - y), base: base, slot: slot, key: key, whole: whole)
        guard isle.columns.count > 1 else {
            let gap = base * (floor - y < base * 3 ? 0.10 : 0.45)
            return fill([ColosseumRect(x: first.x, y: y + gap, width: first.width, height: floor - y - gap)], with: offers, base: base, slot: slot)
        }
        let quoted = quote(tile, box: ColosseumRect(x: first.x, y: y + base * 0.6, width: first.width, height: floor - y - base * 0.6), base: base, slot: slot)
        facts(tile, box: first, from: quoted ?? y, floor: floor, base: base, slot: slot)
        fill(Array(isle.columns.dropFirst()), with: quoted == nil ? offers : offers.filter { $0.kind != .said }, base: base, slot: slot)
    }

    /// Who it is: the program, the model at its level and the machine, or as many of them as can be said
    /// whole. The machine goes first, and then the program, whose face it wears; the model is what is
    /// left. A machine they all share is not worth saying.
    private func who(_ tile: WallTile, size: Double, width: Double) -> ColosseumLine? {
        let parts = tile.metaParts.filter { !isOneMachine || $0 != tile.machine }
        guard !parts.isEmpty else { return nil }
        let isNamed = parts.last == tile.machine
        let fewer = isNamed ? Array(parts.dropLast()) : parts
        let model = fewer.count > 1 ? Array(fewer.dropFirst()) : fewer
        let lines = [parts, fewer, isNamed ? model + [tile.machine] : model, model].filter { !$0.isEmpty }.map {
            ColosseumLine([ColosseumRun($0.joined(separator: " \u{00B7} "), inks.dim)], size: size, width: width)
        }
        return lines.first { !measure($0).cut } ?? lines.last
    }

    /// The air put over what it is doing where what is left under it is too low for another row, so
    /// it does not all gather at the foot of the plate.
    private func lull(_ tile: WallTile, base: Double, in box: ColosseumRect) -> Double {
        let left = box.height - measure(words(tile, base: base, in: box, lines: tile.detail == nil ? 4 : 2)).height
        return left > 0 && left < base * 1.5 ? left * 0.4 : 0
    }

    /// Whether a line `high` in `box` would cost it words of what it is doing, which come before who
    /// it is.
    private func isCut(_ tile: WallTile, by high: Double, base: Double, in box: ColosseumRect) -> Bool {
        !isSaid(tile, under: high, base: base, in: box) && isSaid(tile, under: 0, base: base, in: box)
    }

    /// Whether what it is doing can be said whole in what is left of `box` under lines `high`.
    private func isSaid(_ tile: WallTile, under high: Double, base: Double, in box: ColosseumRect) -> Bool {
        let room = ColosseumRect(x: box.x, y: box.y + high, width: box.width, height: box.height - high - base * 0.34)
        return !measure(words(tile, base: base, in: room, lines: tile.detail == nil ? 4 : 2)).cut
    }

    /// What it is called, a little smaller where that lets it be said whole.
    private func title(_ tile: WallTile, base: Double, width: Double) -> ColosseumLine {
        let lines = [1.18, 1.08].map { ColosseumLine([ColosseumRun(tile.title, inks.text, .semibold)], size: base * $0, width: width) }
        return lines.first { !measure($0).cut } ?? lines[0]
    }

    /// What it is called at the head of `box`: on two lines where one would cut it, as long as that
    /// takes no word from what it is doing. An agent that waits keeps to one, for its room is the
    /// question's.
    private func title(_ tile: WallTile, base: Double, in box: ColosseumRect) -> ColosseumLine {
        let one = title(tile, base: base, width: box.width)
        guard !tile.state.isNeedsYou, measure(one).cut else { return one }
        let two = ColosseumLine([ColosseumRun(tile.title, inks.text, .semibold)], size: base * 1.08, width: box.width, lines: 2)
        return isSaid(tile, under: measure(two).height, base: base, in: box) ? two : one
    }

    private func words(_ tile: WallTile, base: Double, width: Double, lines: Int, size: Double? = nil) -> ColosseumLine {
        ColosseumLine(
            [ColosseumRun(tile.words, inks.text, .medium)], size: base * (size ?? (tile.state.isNeedsYou ? 1.12 : 1.30)), width: width, lines: lines)
    }

    /// What it is doing, as large as it can be said whole in `box`: on more lines before in smaller
    /// type, and cut only where neither helps.
    private func words(_ tile: WallTile, base: Double, in box: ColosseumRect, lines most: Int) -> ColosseumLine {
        let usual = tile.state.isNeedsYou ? 1.12 : 1.30
        var last = words(tile, base: base, width: box.width, lines: 1)
        for size in [usual, 1.12, 1] where size <= usual {
            for lines in (1...most).reversed() {
                let line = words(tile, base: base, width: box.width, lines: lines, size: size)
                let took = measure(line)
                guard took.height <= box.height || lines == 1 else { continue }
                if !took.cut { return line }
                last = line
                break
            }
        }
        return last
    }

    /// Whether it waits for a command to be approved, and the person approves them here.
    func asks(_ tile: WallTile) -> Bool {
        tile.state.isNeedsYou && tile.ask?.isApproval == true && brief.style.approvals == .hold
    }

    /// How tall a button is on an island, a little less where the island itself is low.
    private func buttonHeight(_ isle: ColosseumLayout.Isle) -> Double {
        (brief.screen.touch ? (isle.cell.height < 200 ? 32 : 38) : 30) * brief.screen.textScale
    }

    /// Whether every word of the command it asks to run stands on its plate, which is what makes it
    /// one that may be approved there.
    private func isWhole(_ tile: WallTile, on isle: ColosseumLayout.Isle) -> Bool {
        asks(tile) && needed(tile, on: isle, text: isle.text, beside: isle.asksBeside) <= isle.plate.height
    }

    /// How tall the plate of one that asks has to be for the whole of its command to be read over the
    /// buttons, or `beside` them, the least anybody may approve it by.
    func needed(_ tile: WallTile, on isle: ColosseumLayout.Isle, text base: Double, beside: Bool) -> Double {
        let first = isle.columns[0]
        var high = isle.plate.height - first.height
        high += measure(isle.isLow ? title(tile, base: base, width: first.width) : status(tile, ink: inks.text, base: base, width: first.width)).height
        high += base * 0.10 + (isle.isLow ? base * 0.16 : measure(title(tile, base: base, width: first.width)).height + base * 0.34)
        let wide = beside ? first.width * Self.besideShare : first.width
        let said: Double
        if let detail = tile.detail {
            let command = measure(command(detail, base: base, width: wide, lines: Self.longestCommand))
            guard !command.cut else { return .infinity }
            said = base * 0.84 + command.height
        } else {
            let words = measure(words(tile, base: base, width: wide, lines: 4))
            guard !words.cut else { return .infinity }
            said = words.height
        }
        return high + (beside ? max(said, buttonHeight(isle)) : said + base * 0.4 + buttonHeight(isle))
    }

    private static let longestCommand = 12
    /// How much of the plate's width a command takes when its buttons stand beside it.
    private static let besideShare = 0.52

    /// The room each agent that waits for the person needs where the plate it has is too small.
    private func asking(_ tiles: [String: WallTile], on layout: ColosseumLayout) -> [Int: ColosseumLayout.Room] {
        var out: [Int: ColosseumLayout.Room] = [:]
        for isle in layout.isles {
            guard let tile = seats.agent(in: isle.slot).flatMap({ tiles[$0] }), tile.state.isNeedsYou, tile.ask != nil else { continue }
            let room = reading(tile, on: isle) ?? answering(tile, on: isle)
            if room.plate > isle.plate.height || room.text < isle.text || room.beside { out[isle.slot] = room }
        }
        return out
    }

    /// The room to read the whole of a command over its buttons, in words as large as the island
    /// allows; nil for one that cannot be read there, or is not asked here.
    private func reading(_ tile: WallTile, on isle: ColosseumLayout.Isle) -> ColosseumLayout.Room? {
        guard asks(tile) else { return nil }
        let most = ColosseumLayout.mostPlate(isle.cell) - (isle.slab.height - isle.plate.height)
        let sizes = [isle.text, min(isle.text, 13 * brief.screen.textScale), 11 * brief.screen.textScale]
        for beside in isle.isStrip && isle.cell.height < 190 ? [true, false] : [false, true] where !beside || isle.isStrip {
            for text in sizes {
                let high = needed(tile, on: isle, text: text, beside: beside) + 2
                if high <= most { return ColosseumLayout.Room(plate: high, text: text, beside: beside) }
            }
        }
        return nil
    }

    /// The room for a title, a line of words and a button large enough to press.
    private func answering(_ tile: WallTile, on isle: ColosseumLayout.Isle) -> ColosseumLayout.Room {
        let first = isle.columns[0], base = isle.text
        var high = isle.plate.height - first.height + measure(title(tile, base: base, width: first.width)).height
        if !isle.isLow { high += measure(status(tile, ink: inks.text, base: base, width: first.width)).height + base * 0.18 }
        high += base * 0.70 + measure(words(tile, base: base, width: first.width, lines: 1)).height + buttonHeight(isle)
        let most = ColosseumLayout.mostPlate(isle.cell) - (isle.slab.height - isle.plate.height)
        return ColosseumLayout.Room(plate: min(high, most), text: base, beside: false)
    }

    /// Whether every agent works on the same machine, which the headline has already named.
    private var isOneMachine: Bool { Set(brief.wall.tiles.map(\.machine)).count == 1 }

    /// What it has done so far in one line of counts, at the foot of its first column when what was
    /// said over it left the room.
    private func facts(_ tile: WallTile, box: ColosseumRect, from y: Double, floor: Double, base: Double, slot: Int) {
        guard let line = sums(tile, size: base * 0.88, width: box.width) else { return }
        let high = measure(line).height
        guard floor - high > y + base * 0.5 else { return }
        put(line, key: tile.id + "/facts", slot: slot, x: box.x, y: floor - high)
    }

    /// The counts of what it has done, without the lines it wrote and took out where those do not fit.
    private func sums(_ tile: WallTile, size: Double, width: Double) -> ColosseumLine? {
        guard let words = tile.brief.facts else { return nil }
        func line(_ text: String) -> ColosseumLine { ColosseumLine([ColosseumRun(text, inks.dim)], size: size, width: width) }
        guard measure(line(words)).cut, let lines = words.range(of: " +") ?? words.range(of: " \u{2212}") else { return line(words) }
        return line(String(words[..<lines.lowerBound]))
    }

    /// What it last said, in its own words, as many lines as there is room for, and where they end;
    /// nil when there is nothing to say or too little room to be worth reading.
    private func quote(_ tile: WallTile, box: ColosseumRect, base: Double, slot: Int) -> Double? {
        guard let said = tile.brief.said else { return nil }
        let size = base * 0.95
        let lines = min(6, Int(box.height / (size * 1.36)))
        guard lines >= 2 else { return nil }
        let line = ColosseumLine([ColosseumRun("\u{201C}" + said + "\u{201D}", inks.soft)], size: size, width: box.width, lines: lines)
        return box.y + put(line, key: tile.id + "/said", slot: slot, x: box.x, y: box.y).height
    }

    private static func health(_ left: Double, _ inks: ColosseumInks) -> ColosseumInk {
        if left < 0.12 { return ColosseumInk(inks.palette.failed.lifted(0.1)) }
        if left < 0.3 { return ColosseumInk(inks.palette.needs.lifted(0.05)) }
        return inks.plus
    }

    /// How it stands, in a word and a time; for one that asks to run something, what it asks for.
    private func status(_ tile: WallTile, ink: ColosseumInk, base: Double, width: Double) -> ColosseumLine {
        let word = tile.statusWord(at: brief.now)
        func line(_ text: String) -> ColosseumLine { ColosseumLine([ColosseumRun(text, ink, .semibold)], size: base * 0.94, width: width) }
        guard asks(tile), tile.detail != nil else {
            let short = word.components(separatedBy: " \u{00B7} ")[0]
            return short != word && measure(line(word)).cut ? line(short) : line(word)
        }
        let whole = line(tile.words + " \u{00B7} " + word)
        return measure(whole).cut ? line(tile.words) : whole
    }

    /// How it stands and how much of its window is left, which gives way where there is no room for
    /// both: the bar over them says it too. Who it is stands beside them where the line `isWhole`.
    private func status(
        _ tile: WallTile, state: ColosseumInk, box: ColosseumRect, y: Double, base: Double, isle: ColosseumLayout.Isle, isWhole: Bool
    ) -> Double {
        let size = base * 0.94
        let key = tile.id + "/"
        var room = box.width - size - 6
        var high = 0.0
        let isTight = isle.isLow
            ? measure(title(tile, base: base, width: room - base * 3.4)).cut
            : measure(status(tile, ink: state, base: base, width: room - base * 3.4)).cut
        if let share = tile.contextShare, !isTight {
            let left = ColosseumLine(
                [ColosseumRun("\(Int(((1 - share) * 100).rounded()))%", Self.health(1 - share, inks), .medium)], size: size,
                width: 56 * brief.screen.textScale, alignment: .trailing)
            let took = put(left, key: key + "left", slot: isle.slot, x: box.maxX - left.width, y: y, swaps: true)
            room -= took.width + 10
            high = took.height
        }
        if isle.isLow { return low(tile, state: state, box: box, y: y, base: base, room: room, high: high, slot: isle.slot) }
        let line = status(tile, ink: state, base: base, width: room)
        let took = put(line, key: key + "status", slot: isle.slot, x: box.x + size + 6, y: y, swaps: true)
        high = max(high, took.height)
        if isWhole, room - took.width - base > base * 7, let more = who(tile, size: base * 0.88, width: room - took.width - base) {
            put(more, key: key + "meta", slot: isle.slot, x: box.x + size + 6 + took.width + base, y: y + (took.height - measure(more).height) / 2)
        }
        fix(.glyph(ColosseumGlyph(tile.state)), key: key + "mark", slot: isle.slot,
            rect: ColosseumRect(x: box.x, y: y + (high - size) / 2, width: size, height: size), ink: state)
        return high + base * 0.10
    }

    /// The one line over the words of a plate too low for two: what the agent is on, and how it
    /// stands after it where both can be said whole.
    private func low(
        _ tile: WallTile, state: ColosseumInk, box: ColosseumRect, y: Double, base: Double, room: Double, high: Double, slot: Int
    ) -> Double {
        let size = base * 0.94, key = tile.id + "/"
        let name = title(tile, base: base, width: room)
        let took = put(name, key: key + "title", slot: slot, x: box.x + size + 6, y: y)
        let tall = max(high, took.height)
        let left = room - took.width - base * 0.9
        let stands = status(tile, ink: state, base: base, width: max(1, left))
        if left > base * 3, !measure(stands).cut {
            put(stands, key: key + "status", slot: slot, x: box.x + size + 6 + took.width + base * 0.9, y: y + (took.height - measure(stands).height) / 2, swaps: true)
        }
        fix(.glyph(ColosseumGlyph(tile.state)), key: key + "mark", slot: slot,
            rect: ColosseumRect(x: box.x, y: y + (tall - size) / 2, width: size, height: size), ink: state)
        return tall + base * 0.10
    }

    /// The buttons of an agent that waits, along the foot of its plate; answers where they start.
    /// Approving is offered here only when the `whole` of the command is read here.
    private func ask(_ tile: WallTile, isle: ColosseumLayout.Isle, base: Double, whole: Bool) -> Double? {
        guard tile.state.isNeedsYou, let ask = tile.ask else { return nil }
        let box = isle.columns[0]
        let high = min(buttonHeight(isle), max(26 * brief.screen.textScale, box.height * 0.42))
        let top = box.maxY - high
        let slot = isle.slot
        let needs = ColosseumInk(brief.palette.ink(for: tile.state).lifted(0.08))
        let gap = 8.0
        func button(_ kind: ColosseumControl.Kind, _ title: String, x: Double, width: Double, ink: ColosseumInk, words: ColosseumInk) {
            let rect = ColosseumRect(x: x, y: top, width: width, height: high)
            let name = tile.id + "/button/\(kind)"
            let control = ColosseumControl(
                kind: kind, agent: tile.id, ask: ask.id, rect: rect, label: title,
                value: [tile.title, tile.detail ?? tile.words].filter { !$0.isEmpty }.joined(separator: ", "))
            fix(.button(kind, id: control.id), key: name, slot: slot, rect: rect, ink: ink)
            let line = ColosseumLine(
                [ColosseumRun(title, words, .semibold)], size: min(base * 1.02, high * 0.46), width: width - 12, alignment: .center)
            let took = measure(line)
            put(line, key: name + "/words", slot: slot, x: x + 6, y: rect.midY - took.height / 2)
            page.controls.append(control)
        }
        let answer = brief.answers[tile.id]
        if let answer, let words = answer.words {
            say(answer, words, in: ColosseumRect(x: box.x, y: top, width: box.width, height: high), base: base, slot: slot, key: tile.id + "/answer")
            return top - base * 0.4
        }
        guard whole else {
            let title = ask.isApproval ? Localized.text("Read first") : Localized.text("Answer")
            button(.answer, title, x: box.x, width: min(box.width, 260), ink: needs, words: ColosseumInk(brief.palette.deep))
            return top - base * 0.4
        }
        let wide = isle.asksBeside ? box.width * (0.97 - Self.besideShare) : min(box.width, 420)
        let left = isle.asksBeside ? box.maxX - wide : box.x
        guard answer != .hint else {
            button(.approve, Localized.text("Hold to approve"), x: left, width: wide, ink: needs, words: ColosseumInk(brief.palette.deep))
            return top - base * 0.4
        }
        let deny = (wide - gap) * 0.36
        button(.deny, Localized.text("Deny"), x: left, width: deny, ink: inks.dim, words: inks.text)
        let approve = wide - gap - deny
        let title = approve > base * 9 ? Localized.text("Hold to approve") : Localized.text("Approve")
        button(.approve, title, x: left + deny + gap, width: approve, ink: needs, words: ColosseumInk(brief.palette.deep))
        return top - base * 0.4
    }

    /// What came of the person's answer, where its buttons were.
    private func say(_ answer: ColosseumAnswer, _ words: String, in box: ColosseumRect, base: Double, slot: Int, key: String) {
        let palette = brief.palette, mark = base * 0.94
        let ink: ColosseumInk
        switch answer {
        case .hint, .sending: ink = inks.text
        case .sent(let allow): ink = allow ? ColosseumInk(palette.finished.lifted(0.14)) : inks.soft
        case .failed: ink = ColosseumInk(palette.failed.lifted(0.18))
        }
        let line = ColosseumLine([ColosseumRun(words, ink, .semibold)], size: base, width: box.width - mark - 6, lines: 2)
        fix(.glyph(answer.glyph), key: key + "/mark", slot: slot, rect: ColosseumRect(x: box.x, y: box.midY - mark / 2, width: mark, height: mark), ink: ink)
        put(line, key: key, slot: slot, x: box.x + mark + 6, y: box.midY - measure(line).height / 2)
    }

    private func command(_ text: String, base: Double, width: Double, lines: Int) -> ColosseumLine {
        ColosseumLine([ColosseumRun(Self.unbroken(text), inks.text, mono: true)], size: base * 0.92, width: width - base * 1.1, lines: lines)
    }

    /// A command that is only ever broken between its words, never after the hyphens of a flag.
    static func unbroken(_ command: String) -> String { command.replacingOccurrences(of: "-", with: "-\u{2060}") }

    /// What it is doing, in the largest words on the plate, and the command under them.
    private func saying(_ tile: WallTile, box: ColosseumRect, base: Double, slot: Int, key: String, whole: Bool = false) -> Double {
        var y = box.y
        let size = base * (tile.state.isNeedsYou ? 1.12 : 1.30)
        let words = words(tile, base: base, in: box, lines: tile.detail == nil ? 4 : 2)
        let isSaid = asks(tile) && tile.detail != nil
        if box.height > size, !isSaid {
            y += put(words, key: key + "words", slot: slot, x: box.x, y: y).height
        }
        guard let detail = tile.detail, detail != tile.words else { return y + exactly(tile, box: box, from: y, base: base, slot: slot, key: key) }
        let isCommand = tile.ask?.isApproval ?? (tile.rewritable != nil)
        let pad = isCommand ? base * 0.42 : 0
        let left = box.maxY - y - base * 0.3 - pad * 2
        let lines = whole ? Self.longestCommand : Int(left / (base * 1.28))
        guard lines >= 1 else { return y }
        y += isSaid ? 0 : base * 0.3
        let line = isCommand
            ? command(detail, base: base, width: box.width, lines: min(lines, Self.longestCommand))
            : ColosseumLine([ColosseumRun(detail, inks.soft)], size: base, width: box.width, lines: min(lines, 6))
        let took = measure(line)
        if isCommand {
            fix(.well, key: key + "well", slot: slot,
                rect: ColosseumRect(x: box.x, y: y, width: box.width, height: took.height + pad * 2), ink: inks.dim)
        }
        put(line, key: key + "detail", slot: slot, x: box.x + (isCommand ? base * 0.55 : 0), y: y + pad)
        return y + took.height + pad * 2
    }

    /// The very command, host or name a call is about, under the plain words for it; answers how much
    /// room that took.
    private func exactly(_ tile: WallTile, box: ColosseumRect, from y: Double, base: Double, slot: Int, key: String) -> Double {
        guard !tile.state.isNeedsYou, let object = tile.steps.first(where: { $0.outcome == .running })?.object, !object.isEmpty,
            !tile.words.contains(object)
        else { return 0 }
        let line = ColosseumLine([ColosseumRun(Self.unbroken(object), inks.soft, mono: true)], size: base * 0.88, width: box.width, lines: 2)
        let took = measure(line)
        guard y + base * 0.1 + took.height <= box.maxY else { return 0 }
        put(line, key: key + "exactly", slot: slot, x: box.x, y: y + base * 0.1)
        return took.height + base * 0.1
    }

    /// Fills what is left with the most useful things there are to say, one after another down each
    /// column. The list of what it did gives way to whatever comes after it: that has a length of its
    /// own, and a list of the past can stop anywhere.
    private func fill(_ columns: [ColosseumRect], with offers: [Part], base: Double, slot: Int) {
        let gap = base * (columns[0].width < base * 22 && offers.first?.kind == .squad ? 0.45 : 0.75)
        var parts = offers
        func height(_ part: Part, _ rows: Int) -> Double { part.rows.prefix(rows).reduce(0) { $0 + measure($1.line).height + base * 0.12 } }
        for (index, box) in columns.enumerated() {
            var y = box.y
            while !parts.isEmpty {
                let part = parts[0]
                var room = box.maxY - y
                if part.kind == .steps, index == columns.count - 1 {
                    let later = parts.dropFirst().filter { $0.kind == .squad || $0.kind == .plan }
                    let wanted = later.reduce(0) { $0 + gap + height($1, min($1.cap, max($1.floor, 3))) }
                    room = max(min(room, height(part, 2)), room - wanted)
                }
                var high = 0.0, taken = 0
                for row in part.rows.prefix(part.cap) {
                    let took = measure(row.line).height + base * 0.12
                    guard high + took <= room + 0.5 else { break }
                    high += took
                    taken += 1
                }
                guard taken > 0, taken >= min(part.floor, part.rows.count) else {
                    if index < columns.count - 1, part.kind != .files { break }
                    parts.removeFirst()
                    continue
                }
                set(part, taken, at: ColosseumPoint(x: box.x, y: y), width: box.width, base: base, slot: slot)
                y += high + gap
                parts.removeFirst()
            }
        }
    }

    private func set(_ part: Part, _ count: Int, at origin: ColosseumPoint, width: Double, base: Double, slot: Int) {
        var y = origin.y
        for row in part.rows.prefix(count) {
            var x = origin.x
            let took = measure(row.line)
            if let (glyph, ink) = row.glyph {
                let size = base * 0.78
                fix(.glyph(glyph), key: row.key + "/mark", slot: slot,
                    rect: ColosseumRect(x: x, y: y + (min(took.height, base * 1.35) - size) / 2, width: size, height: size), ink: ink)
                x += base * 1.22
            }
            put(row.line, key: row.key, slot: slot, x: x, y: y)
            if let tail = row.tail {
                put(tail, key: row.key + "/tail", slot: slot, x: origin.x + width - tail.width, y: y, swaps: true)
            }
            y += took.height + base * 0.12
        }
    }

    private func offers(_ tile: WallTile, base: Double, width: Double, single: Bool) -> [Part] {
        var out: [Part] = []
        let key = tile.id + "/"
        let marked = width - base * 1.22
        let size = base * 0.95
        func counts(_ added: Int?, _ removed: Int?) -> [ColosseumRun] {
            var runs: [ColosseumRun] = []
            if let added, added > 0 { runs.append(ColosseumRun("  +\(added)", inks.plus, .medium)) }
            if let removed, removed > 0 { runs.append(ColosseumRun("  \u{2212}\(removed)", inks.minus, .medium)) }
            return runs
        }
        /// A name with its counts after it; one too long for both is cut before them, so the counts stay.
        func counted(_ name: ColosseumRun, _ counts: [ColosseumRun], size: Double, width: Double) -> (line: ColosseumLine, tail: ColosseumLine?) {
            let whole = ColosseumLine([name] + counts, size: size, width: width)
            guard !counts.isEmpty, measure(whole).cut else { return (whole, nil) }
            let tail = ColosseumLine(counts, size: size, width: width * 0.6)
            let wide = measure(tail).width.rounded(.up) + 1
            guard width - wide > size * 4 else { return (ColosseumLine([name], size: size, width: width), nil) }
            return (ColosseumLine([name], size: size, width: width - wide), ColosseumLine(counts, size: size, width: wide, alignment: .trailing))
        }
        let said = tile.steps.filter { !($0.outcome == .running && ($0.plain ?? $0.words) == tile.words) }
        let steps = Part(
            kind: .steps,
            rows: said.prefix(single ? 3 : 8).map { step in
                let ink = step.outcome == .failed ? inks.minus : (step.outcome == .running ? ColosseumInk(brief.palette.working.lifted(0.1)) : inks.dim)
                let (line, tail) = counted(ColosseumRun(step.plain ?? step.words, inks.soft), counts(step.added, step.removed), size: size, width: marked)
                return Part.Row(line: line, key: key + "step/" + step.id, glyph: (ColosseumGlyph(step.outcome), ink), tail: tail)
            })
        let live = tile.workers.filter { !$0.state.isFinished }
        let squad = Part(
            kind: .squad,
            rows: live.map { worker in
                let ink = ColosseumInk(brief.palette.ink(for: worker.state).lifted(0.14))
                let tail = worker.todosTotal > 0
                    ? ColosseumLine(
                        [ColosseumRun("\(worker.todosDone)/\(worker.todosTotal)", inks.dim, .medium)], size: size, width: base * 3, alignment: .trailing)
                    : nil
                var runs = [ColosseumRun(worker.title, inks.text, .medium)]
                if !worker.words.isEmpty { runs.append(ColosseumRun("  " + worker.words, inks.soft)) }
                return Part.Row(
                    line: ColosseumLine(runs, size: size, width: marked - (tail == nil ? 0 : base * 3)), key: key + "worker/" + worker.id,
                    glyph: (ColosseumGlyph(worker.state), ink), tail: tail)
            }, cap: single ? 2 : 99)
        var plan = Part(kind: .plan, rows: [])
        if let list = tile.brief.plan {
            plan.rows.append(
                Part.Row(line: ColosseumLine([ColosseumRun(list.headline, inks.dim, .semibold)], size: size * 0.94, width: width), key: key + "plan"))
            if let current = list.current {
                plan.rows.append(
                    Part.Row(line: ColosseumLine([ColosseumRun(current, inks.text)], size: size, width: marked), key: key + "plan/now",
                        glyph: (.dot, ColosseumInk(brief.palette.working.lifted(0.1)))))
            }
            for (index, next) in list.next.enumerated() {
                plan.rows.append(
                    Part.Row(line: ColosseumLine([ColosseumRun(next, inks.soft)], size: size, width: marked), key: key + "plan/\(index)",
                        glyph: (.dot, inks.dim.faded(0.45))))
            }
            plan.floor = 2
            plan.cap = single ? 3 : 7
        }
        let words = tile.brief.said.map { "\u{201C}" + $0 + "\u{201D}" }
        let quote = Part(
            kind: .said,
            rows: words.map {
                [Part.Row(line: ColosseumLine([ColosseumRun($0, inks.soft)], size: size, width: width, lines: single ? 3 : 6), key: key + "said")]
            } ?? [])
        let files = Part(
            kind: .files,
            rows: tile.brief.files.reversed().prefix(12).map { file in
                let (line, tail) = counted(
                    ColosseumRun(file.name, inks.soft, mono: true), counts(file.added, file.removed), size: size * 0.94, width: width)
                return Part.Row(line: line, key: key + "file/" + file.name, tail: tail)
            })
        let facts = Part(
            kind: .facts,
            rows: sums(tile, size: size * 0.94, width: width).map { [Part.Row(line: $0, key: key + "facts")] } ?? [])
        out = single ? [squad, steps, plan, quote, facts] : [steps, squad, plan, quote, files]
        return out.filter { !$0.rows.isEmpty }
    }
}
