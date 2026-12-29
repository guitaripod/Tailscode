import CodingAgentKit
import Foundation

extension ColosseumScene {
    /// Everything there is to read: the plates' words, bars and marks standing with their islands,
    /// the headline and the stands over all.
    mutating func read() {
        guard let page else { return }
        drift = drifted
        for one in print.fixed {
            fix(one.said, alpha: ColosseumMath.smooth((time - one.since) / ColosseumPrint.comes))
        }
        for (one, since) in print.leavingFixed where time - since < ColosseumPrint.goes {
            fix(one.said, alpha: 1 - ColosseumMath.unit((time - since) / ColosseumPrint.goes))
        }
        for word in print.words {
            write(word.said, at: ColosseumPrint.place(word, at: time), alpha: ColosseumMath.smooth((time - word.since) / ColosseumPrint.comes), page.sheet)
        }
        for (word, since) in print.leaving where time - since < ColosseumPrint.goes {
            write(
                word.said, at: ColosseumPrint.place(word, at: since), alpha: 1 - ColosseumMath.unit((time - since) / ColosseumPrint.goes), page.sheet)
        }
    }

    /// How far words are from their place in the dark, in whole pixels: a world left on for days moves
    /// them about a little, so no screen keeps their shadow.
    private var drifted: ColosseumPoint {
        guard dim > 0 else { return ColosseumPoint(x: 0, y: 0) }
        let reach = 3 * screen.scale * min(1, dim * 2)
        return ColosseumPoint(x: (reach * sin(time / 47)).rounded(), y: (reach * sin(time / 71)).rounded())
    }

    /// How far what stands on an island is from its place now, and how much of it there is.
    private func lift(_ slot: Int?) -> (alive: Double, drop: Double) {
        guard let slot else { return (1, 0) }
        return stands[slot]?.lift(at: time) ?? (0, 0)
    }

    private mutating func write(_ said: ColosseumInscription, at place: ColosseumPoint, alpha: Double, _ sheet: (width: Int, height: Int)) {
        let (alive, drop) = lift(said.slot)
        guard alpha * alive > 0.004 else { return }
        let scale = screen.scale, pad = Double(ColosseumSheet.pad)
        let left = (place.x * scale).rounded() - pad + drift.x, top = ((place.y + drop) * scale).rounded() - pad + drift.y
        let wide = Double(said.region.width), tall = Double(said.region.height)
        canvas.put(
            said.slot == nil ? .overWord : .word, (left + wide / 2) / scale, (top + tall / 2) / scale, wide / scale, tall / scale,
            color: Four(1, 1, 1, Float(alpha * alive)), a: said.region.share(of: sheet))
    }

    private mutating func fix(_ said: ColosseumFixture, alpha: Double) {
        let (alive, drop) = lift(said.slot)
        let share = alpha * alive
        guard share > 0.004 else { return }
        let over = said.slot == nil
        let plate: ColosseumShelf = over ? .overPlate : .plate
        var box = said.rect
        box.x += drift.x / screen.scale
        box.y += drop + drift.y / screen.scale
        let ink = said.ink.four
        func faded(_ color: Four, _ by: Double) -> Four { Four(color.x, color.y, color.z, color.w * Float(by * share)) }
        switch said.kind {
        case .health(let left):
            let value = said.slot.flatMap(war.index(in:)).flatMap { war.fighters[$0].health?.value(at: time) } ?? left
            bar(plate, box, faded(ink, 1), share: value, track: faded(Four(1, 1, 1, 0.10), 1), halo: 3)
        case .glyph(let glyph):
            canvas.put(
                over ? .overGlyph : .glyph, box.midX, box.midY, box.width, box.height, kind: glyph.rawValue, color: faded(ink, 1),
                a: Four(isStill ? 0 : 1, 0, 0, 0))
        case .well:
            canvas.put(
                plate, box.midX, box.midY, box.width, box.height, color: faded(Four(0, 0, 0, 0.34), 1), a: Four(Float(7 * screen.scale), 0, 1, 0))
        case .pane:
            let near = hovered.map { $0.hasPrefix("agent|") && said.key == "pane/" + $0.dropFirst(6) } ?? false, round = Float(min(14, box.height * 0.3) * screen.scale)
            card(plate, box, round: round, ground: faded(Four(0.028, 0.034, 0.052, 0.80), 1), gleams: 0.30, ink: faded(ink, near ? 0.12 : 0.05), edge: share * (near ? 0.70 : 0.30))
        case .chip:
            let near = hovered.map { $0.hasPrefix("chip|") && said.key == "chip/" + $0.dropFirst(5) } ?? false
            let round = Float((box.height < 40 ? box.height * 0.5 : 13) * screen.scale)
            card(plate, box, round: round, ground: faded(Four(0.055, 0.065, 0.095, 0.70), 1), gleams: 0.35, ink: faded(ink, near ? 0.16 : 0.05), edge: share * (near ? 0.55 : 0.18))
        case .button(let kind, let id): button(kind, id, said, box, plate, share)
        case .tool(let kind): tool(kind, box, plate, share)
        case .hour(let ribbon): hour(ribbon, box, plate, share)
        }
    }

    /// A card: its ground, the breath of its ink over that, and its edge in the ink, in one coat. The two over one another
    /// are worked out here, since a card is much of the screen and every coat of it is paid for in full.
    private mutating func card(_ shelf: ColosseumShelf, _ box: ColosseumRect, round: Float, ground: Four, gleams: Float, ink: Four, edge: Double) {
        let shine: Float = 0.84, over = ink.w, whole = ground.w * (1 - over) + over, hue = Light(ink.x, ink.y, ink.z)
        let light = Light(ground.x, ground.y, ground.z) * (ground.w * (1 - over) * (shine + 0.15 * gleams)) + hue * (over * shine)
        canvas.put(
            shelf, box.midX, box.midY, box.width, box.height, seed: edge, color: Four(hue, 0), a: Four(round, 0, -1, Float(screen.scale)),
            b: Four(light / max(whole, 0.001), whole))
    }

    private mutating func bar(_ shelf: ColosseumShelf, _ box: ColosseumRect, _ color: Four, share: Double, track: Four, halo: Double) {
        let pad = halo * screen.scale
        canvas.put(
            shelf, box.midX, box.midY, box.width + halo * 2, box.height + halo * 2, t: 1, color: color,
            a: Four(Float(box.height * 0.5 * screen.scale), Float(pad), Float(ColosseumMath.unit(share)), 0), b: track)
    }

    /// A button as it is pressed: lit under the pointer, sunk under the finger, and filling from
    /// the left for as long as an approval is held.
    private mutating func button(
        _ kind: ColosseumControl.Kind, _ id: String, _ said: ColosseumFixture, _ rect: ColosseumRect, _ shelf: ColosseumShelf, _ alpha: Double
    ) {
        let near = hovered == id, down = pressed == id
        let ink = said.ink.four
        let box = down ? rect.inset(1.2, 1.2) : rect
        let round = Float(min(box.height * 0.5, 13) * screen.scale)
        func put(_ color: Four, line: Double = 0, gleam: Double = 0, filled: Double = 1, halo: Double = 0) {
            canvas.put(
                shelf, box.midX, box.midY, box.width + halo * 2, box.height + halo * 2, seed: line, t: gleam, color: color,
                a: Four(round, Float(halo * screen.scale), Float(filled), Float(screen.scale)))
        }
        guard kind != .deny else {
            return put(Four(ink.x, ink.y, ink.z, Float((near ? 0.30 : 0.17) * alpha)), line: 0.55 * alpha)
        }
        let beat = isStill || kind == .answer ? 0 : 0.5 + 0.5 * sin(time * 2.4)
        put(Four(ink.x, ink.y, ink.z, Float((near ? 1.0 : 0.90) * alpha)), gleam: 1, halo: 7 + 3 * beat)
        guard kind == .approve, down, let held, held > 0 else { return }
        put(Four(1, 1, 1, Float(0.46 * alpha)), filled: held)
    }

    /// One of the client's own buttons: a bead of dark glass in the corner.
    private mutating func tool(_ kind: ColosseumControl.Kind, _ rect: ColosseumRect, _ shelf: ColosseumShelf, _ alpha: Double) {
        let near = hovered.map { $0 == kind.word + "|" } ?? false, down = pressed.map { $0 == kind.word + "|" } ?? false
        let shown = alpha * (near || down ? 1 : attended)
        let side = rect.width - (down ? 11 : 8), round = Float(side * 0.5 * screen.scale)
        canvas.put(
            shelf, rect.midX, rect.midY, side, side, seed: (near ? 0.55 : 0.26) * shown, t: 0.35,
            color: Four(near ? 0.13 : 0.055, near ? 0.15 : 0.065, near ? 0.20 : 0.095, Float(0.58 * shown)), a: Four(round, 0, 1, Float(screen.scale)))
        let mark = side * (kind == .close || kind == .more ? 0.40 : 0.54)
        canvas.put(
            .overGlyph, rect.midX, rect.midY, mark, mark, kind: kind.glyph.rawValue, color: Four(1, 1, 1, Float(0.92 * shown)))
    }

    /// The hour the agents just had: what they were at, what nobody watched, and how each turn ended.
    private mutating func hour(_ ribbon: WallRibbon, _ box: ColosseumRect, _ shelf: ColosseumShelf, _ alpha: Double) {
        let round = Float(box.height * 0.5 * screen.scale)
        canvas.put(shelf, box.midX, box.midY, box.width, box.height, color: Four(1, 1, 1, Float(0.17 * alpha)), a: Four(round, 0, 1, 0))
        func span(_ from: Double, _ to: Double, _ color: Four) {
            let wide = max(box.height * 0.6, (to - from) * box.width)
            canvas.put(shelf, box.x + from * box.width + wide / 2, box.midY, wide, box.height, color: color, a: Four(round, 0, 1, 0))
        }
        for gap in ribbon.unseen { span(gap.lowerBound, gap.upperBound, Four(0, 0, 0, Float(0.24 * alpha))) }
        for one in ribbon.spans {
            let ink: WallInk
            switch one.phase {
            case .working: ink = palette.working
            case .needsYou: ink = palette.needs
            case .background: ink = palette.thinking
            }
            let glow = Self.glow(ink)
            span(one.from, one.to, Four(glow, Float(0.62 * alpha)))
        }
        for mark in ribbon.marks {
            let ink: WallInk
            switch mark.outcome {
            case .done: ink = palette.finished
            case .failed: ink = palette.failed
            default: ink = palette.dim
            }
            let side = box.height + 3
            let glow = Self.glow(ink.lifted(0.2))
            canvas.put(
                shelf, box.x + mark.at * box.width, box.midY, side, side, color: Four(glow, Float(alpha)), a: Four(Float(side * 0.5 * screen.scale), 0, 1, 0))
        }
    }
}
