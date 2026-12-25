import CodingAgentKit
import Foundation

extension ColosseumScene {
    /// An island and what stands on it whoever lives there: its rock, its two fires, the maker's
    /// banner, the plan's monument, the engine of any background work, and the weather.
    mutating func island(_ stand: ColosseumStand) {
        let isle = stand.live(at: time)
        let (alive, drop) = stand.presence(at: time)
        guard alive > 0.003 else { return }
        let fighter = war.fighter(in: isle.slot)
        rock(stand.isle, fighter, alive: alive, drop: drop, shift: stand.shift(at: time))
        fires(isle, fighter, alive: alive, drop: drop)
        guard page?.layout.isCamp != true else { return }
        if let fighter {
            banner(isle, fighter, alive: alive, drop: drop)
            monument(isle, fighter, alive: alive, drop: drop)
            engines(isle, fighter, alive: alive, drop: drop)
            weather(isle, fighter, alive: alive)
        }
    }

    /// The rock in four pieces round the plate, and the plate by itself on a shelf over everything the
    /// fight throws about, so no light, no smoke and nobody's fire ever crosses what is read. While its
    /// ground is `shift` from its place the top goes with it, the roots stay and what is between is
    /// drawn out or pressed together.
    private mutating func rock(_ isle: ColosseumLayout.Isle, _ fighter: ColosseumFighter?, alive: Double, drop: Double, shift: Double) {
        let box = isle.painted
        var tint = Light(0.12, 0.30, 0.55)
        var shine: Float = 0.25
        if let fighter {
            tint = ColosseumLook.linear(palette.ink(for: fighter.tile.state))
            switch fighter.stance {
            case .fighting, .tending: shine = 0.75
            case .meditating: shine = 0.70 + 0.18 * Float(sin(time * 1.9))
            case .frozen:
                let hurry = fighter.tile.state == .needsYou(.overdue) ? 4.4 : 2.2
                shine = isStill ? 1.3 : 1.15 + 0.45 * Float(sin(time * hurry))
            case .dazed: shine = 0.65
            case .knockout: shine = 0.95
            case .victory: shine = 0.75
            case .quiet, .bowing, .ghost: shine = 0.30
            }
        }
        let over: Float = hovered == "agent|" + (fighter?.id ?? "-") ? 1 : 0
        let pane = isle.plate.inset(-2 * isle.unit, -2 * isle.unit)
        let stretch = 1 - pane.height / max(1, pane.height - shift)
        func lay(_ shelf: ColosseumShelf, _ x: Double, _ y: Double, _ maxX: Double, _ maxY: Double, by off: Double = 0, stretch: Double = 0) {
            canvas.put(
                shelf, (x + maxX) / 2, (y + maxY) / 2 + drop, maxX - x, maxY - y, color: Four(tint, shine), a: Four(over, Float(alive), 0, 0),
                b: Four(0, Float((drop + off) * screen.scale), Float(stretch), Float((maxY + drop) * screen.scale)))
        }
        lay(.isle, box.x, box.y + shift, box.maxX, pane.y + shift, by: shift)
        lay(.isle, box.x, pane.y + shift, pane.x, pane.maxY, stretch: stretch)
        lay(.isle, pane.maxX, pane.y + shift, box.maxX, pane.maxY, stretch: stretch)
        lay(.isle, box.x, pane.maxY, box.maxX, box.maxY)
        guard shift == 0, alive == 1, let glass = glass(of: isle, drop: drop) else {
            return lay(.pane, pane.x, pane.y + shift, pane.maxX, pane.maxY, stretch: stretch)
        }
        lay(.pane, pane.x, pane.y, pane.maxX, glass.y - drop)
        lay(.pane, pane.x, glass.y - drop, glass.x, glass.maxY - drop)
        lay(.pane, glass.maxX, glass.y - drop, pane.maxX, glass.maxY - drop)
        lay(.pane, pane.x, glass.maxY - drop, pane.maxX, pane.maxY)
        lay(.glass, glass.x, glass.y - drop, glass.maxX, glass.maxY - drop)
    }

    /// The middle of an island's plate, in from its bright edge: whole pixels nothing shows through and
    /// no relief is on, so what is behind them need not be drawn and they cost two looks instead of
    /// five. Nil for a plate too small to have one.
    private func glass(of isle: ColosseumLayout.Isle, drop: Double) -> ColosseumRect? {
        let edge = 12 * isle.unit, scale = screen.scale, plate = isle.plate
        let x = ((plate.x + edge) * scale).rounded(.up) / scale, y = ((plate.y + edge + drop) * scale).rounded(.up) / scale
        let maxX = ((plate.maxX - edge) * scale).rounded(.down) / scale, maxY = ((plate.maxY - edge + drop) * scale).rounded(.down) / scale
        guard maxX > x, maxY > y else { return nil }
        return ColosseumRect(x: x, y: y, width: maxX - x, height: maxY - y)
    }

    /// Everything of the screen the sky can be seen in: all of it but the middles of the plates and
    /// the earth at the front, which are drawn over it later and let nothing through.
    func openSky() -> [ColosseumRect] {
        var hidden = stands.values.compactMap { stand -> ColosseumRect? in
            let (alive, drop) = stand.presence(at: time)
            guard alive == 1, stand.shift(at: time) == 0 else { return nil }
            return glass(of: stand.isle, drop: drop)
        }
        if let layout {
            let top = ((screen.height - layout.bank.middle + 12 * layout.frontUnit) * screen.scale).rounded(.up) / screen.scale
            if top < screen.height { hidden.append(ColosseumRect(x: 0, y: top, width: screen.width, height: screen.height - top)) }
        }
        return ColosseumRect(x: 0, y: 0, width: screen.width, height: screen.height).without(hidden)
    }

    /// The two fires at an island's ends burn as hard as its agent works.
    private mutating func fires(_ isle: ColosseumLayout.Isle, _ fighter: ColosseumFighter?, alive: Double, drop: Double) {
        let k = isle.unit
        var gain = 0.55
        if let fighter {
            switch fighter.stance {
            case .fighting: gain = 1.05 + 0.25 * min(1, Double(fighter.tile.steps.count) / 6)
            case .meditating, .tending: gain = 0.95
            case .frozen: gain = 1.15
            case .victory: gain = 1.2
            case .dazed, .quiet: gain = 0.70
            case .bowing, .knockout: gain = 0.50
            case .ghost: gain = 0.26
            }
        }
        for (n, x) in [isle.cell.x + 13 * k, isle.cell.maxX - 13 * k].enumerated() {
            let y = isle.back(0.10) + drop
            let seed = Double(isle.slot) * 2.3 + Double(n) * 5.1
            canvas.put(.stone, x, y - 6 * k, 15 * k, 13 * k, color: Four(0, 0, 0, Float(alive)), a: Four(0, 0, Float(seed), 1.3), b: Four(Float(k * screen.scale) * 0.5, 0, 0, 0))
            let tall = 48 * k * (0.62 + 0.38 * gain) * alive
            canvas.put(
                .flame, x, y - 10 * k - tall / 2, 30 * k * (0.8 + 0.2 * gain), tall, seed: seed,
                color: Four(1.0, 0.36, 0.05, Float(alive)), a: Four(Float(0.85 + 0.25 * gain), Float(isStill ? 0.25 : 1), 0, 0), b: Four(1.0, 0.72, 0.20, 0))
            let flicker = isStill ? 1 : 1 + 0.10 * sin(time * 9.3 + seed * 4) + 0.07 * sin(time * 14.7 + seed)
            let night = Double(0.45 + 0.55 * look.night)
            canvas.lamp(x, y - 34 * k, 340 * k, 330 * k, tint: Light(1, 0.42, 0.10), gain: 0.55 * gain * flicker * alive * night, falloff: 6)
        }
    }

    private mutating func banner(_ isle: ColosseumLayout.Isle, _ fighter: ColosseumFighter, alive: Double, drop: Double) {
        let k = isle.unit
        let tall = min(isle.stage.height * 0.60, 172 * k)
        let x = isle.bannerX, foot = isle.back(0.72) + drop
        let wide = isle.bannerWidth
        canvas.put(.shade, x, foot, wide * 1.3, 9 * k, color: Four(0, 0, 0, 0.5 * Float(alive)))
        let up = ColosseumMath.easeOut((time - fighter.joined - 0.5) / 0.7) * alive
        guard up > 0.01 else { return }
        let pixel = Float(k * screen.scale)
        canvas.put(.stone, x, foot - tall * up / 2, 4.2 * k, tall * up, color: Four(0, 0, 0, 1), a: Four(0, 0, 3, 1), b: Four(pixel * 0.3, 0, 0, 0))
        canvas.put(.stone, x, foot - tall * up + 2 * k, wide + 9 * k, 4 * k, color: Four(0, 0, 0, 1), a: Four(0, 0, 5, 1), b: Four(pixel * 0.3, 0, 0, 0))
        let guise = fighter.guise
        let fades: Float = fighter.stance == .ghost ? 0.35 : 1
        canvas.put(
            .cloth, x, foot - tall * up + 4 * k, wide, tall * 0.66 * up, seed: Double(fighter.seed % 628) / 100,
            color: Four(guise.hue * fades, 1), a: guise.mark.flatMap { marks[$0] } ?? Four(0, 0, 0, 0),
            b: Four(guise.studs, guise.power ? 1 : 0, 0, 0))
    }

    /// The plan as a tower of stones: laid ones burn with the maker's colour, the one in hand
    /// pulses, the rest are only drawn in the air. An agent with no plan has a bare post to spar at.
    private mutating func monument(_ isle: ColosseumLayout.Isle, _ fighter: ColosseumFighter, alive: Double, drop: Double) {
        let k = isle.unit
        let foot = isle.monument.offset(0, drop)
        let pixel = Float(k * screen.scale)
        canvas.put(.shade, foot.x, foot.y, 90 * k, 15 * k, color: Four(0, 0, 0, 0.6 * Float(alive)))
        let stones = fighter.monument
        let hue = fighter.guise.hue
        let glow = max(hue.x, max(hue.y, hue.z)) < 0.35 ? hue * 2 : hue
        guard stones.stones > 0 else {
            canvas.put(.stone, foot.x, foot.y - 5 * k, 38 * k, 11 * k, color: Four(0, 0, 0, Float(alive)), a: Four(0, 0, 1, 0.9), b: Four(pixel, 0, 0, 0))
            canvas.put(
                .stone, foot.x, foot.y - 36 * k, 21 * k, 52 * k, color: Four(glow, Float(alive)),
                a: Four(fighter.act.target == nil && fighter.act.move.isCall ? 0.7 : 0.12, 1, 2, 0.8), b: Four(pixel, 0, 0, 0))
            return
        }
        let count = Double(stones.stones)
        let high = min(27 * k, isle.stage.height * 0.66 / max(5, count))
        let since = time - stones.laidAt
        let come = ColosseumMath.easeOut((time - stones.since) / 0.9)
        for n in 0..<stones.stones {
            let place = Double(n)
            let isLaid = n < stones.laid
            let falls = isLaid && n >= stones.before && since < 0.42 && !isStill
            let up = falls ? isle.stage.height * 0.95 * (1 - pow(max(0, since) / 0.42, 2)) : 0
            let current = n == stones.laid && fighter.stance == .fighting
            let wide = 58 * k * (1 - 0.40 * place / max(4, count))
            let fresh = isLaid && n >= stones.before ? Float(ColosseumMath.fade(since, from: 0.42, over: 1.2)) : 0
            canvas.put(
                .stone, foot.x, foot.y - high * (place + 0.5) - up, wide * (0.7 + 0.3 * come), high - 1 * k,
                color: Four(glow * (1 + fresh * 1.6), isLaid || current ? Float(alive) : 0),
                a: Four(isLaid ? 1 : (current ? 0.55 : 0), current ? 1 : 0, Float(n + isle.slot * 3), 0.93), b: Four(pixel, 0, 0, 0))
        }
        let top = foot.y - high * Double(stones.laid)
        if stones.laid > 0 {
            canvas.lamp(foot.x, (foot.y + top) / 2, 200 * k, 90 * k + (foot.y - top) * 1.6, tint: fighter.guise.glow, gain: 0.20 * alive, falloff: 4)
        }
        if stones.whole {
            canvas.light(.light, .glint, foot.x, top - 6 * k, 60 * k, 60 * k, turn: time * 0.4, tint: Light(1, 0.86, 0.5), alpha: 0.8 * alive)
            canvas.lamp(foot.x, top, 220 * k, 220 * k, tint: Light(1, 0.8, 0.4), gain: 0.5 * alive)
        }
    }

    /// Work left running in the background: a small engine a piece, its lamp amber when it is stuck.
    private mutating func engines(_ isle: ColosseumLayout.Isle, _ fighter: ColosseumFighter, alive: Double, drop: Double) {
        let k = isle.unit
        var jobs = fighter.engines.prefix(2).map { $0.state == .background(stuck: true) }
        if jobs.isEmpty, case .background(let stuck) = fighter.tile.state { jobs = [stuck] }
        for (n, stuck) in jobs.enumerated() {
            let side = 54 * k * (n == 0 ? 1 : 0.84)
            let x = isle.across(1) - isle.facing * (44 + 50 * Double(n)) * k
            let shiver = isStill || stuck ? 0 : sin(time * 23 + Double(n)) * 0.5 * k
            let y = isle.back(0.30) - side / 2 + drop + shiver
            let turn = stuck ? 0.6 + 0.05 * sin(time * 9) : (isStill ? 0.6 : time * 1.5)
            let lamp = stuck ? Self.glow(palette.needs) : Self.glow(palette.working)
            canvas.put(.shade, x, isle.back(0.30) + drop, side * 1.1, side * 0.2, color: Four(0, 0, 0, 0.55 * Float(alive)))
            canvas.put(
                .engine, x, y, side, side, color: Four(lamp, Float(alive)), a: Four(Float(turn), stuck ? 9 : 3.2, 0, 0))
            guard !stuck, !isStill else { continue }
            for p in 0..<4 {
                let life = (time * 0.42 + Double(p) / 4).truncatingRemainder(dividingBy: 1)
                canvas.put(
                    .smoke, x - side * 0.18 + sin(life * 5 + Double(p)) * 5 * k, y - side * (0.42 + life * 1.1), side * (0.20 + 0.42 * life),
                    side * (0.20 + 0.42 * life), seed: Double(p) * 1.7 + Double(n), color: Four(0.62, 0.64, 0.68, Float(0.34 * sin(life * .pi) * alive)))
            }
        }
    }

    /// The air over an island, which is how its agent stands: a storm while the provider keeps it
    /// waiting, snow when nothing has come from it for a while, fog when its machine is gone, smoke
    /// over one that is down, light rising round one that thinks.
    private mutating func weather(_ isle: ColosseumLayout.Isle, _ fighter: ColosseumFighter, alive: Double) {
        let k = isle.unit, size = isle.size
        let come = ColosseumMath.smooth((time - fighter.stanceSince) / 1.2) * alive
        let home = isle.home
        switch fighter.stance {
        case .meditating:
            canvas.light(
                .backLight, .circle, home.x, home.y, size * 1.34, size * 0.33, t: 1, tint: Self.glow(palette.thinking), alpha: 0.70 * come)
            canvas.lamp(home.x, home.y - size * 0.3, size * 3.6, size * 2.8, tint: Self.glow(palette.thinking), gain: 0.50 * come)
            guard !isStill else { return }
            for n in 0..<12 {
                let seed = fighter.seed &+ UInt64(n)
                let life = (time * (0.16 + 0.10 * ColosseumMath.chance(seed, 1)) + ColosseumMath.chance(seed, 2)).truncatingRemainder(dividingBy: 1)
                let turn = time * 0.7 + Double(n) * 2.4
                let reach = size * (0.72 - 0.42 * life)
                let dot = size * (0.05 + 0.05 * ColosseumMath.chance(seed, 3))
                canvas.light(
                    .light, .glow, home.x + cos(turn) * reach, home.y - life * size * 1.35 + sin(turn) * size * 0.06, dot * 2, dot * 2,
                    tint: Self.glow(palette.thinking), alpha: sin(life * .pi) * come)
            }
        case .dazed:
            storm(isle, fighter, come)
        case .quiet:
            guard !isStill else { return }
            for n in 0..<18 {
                let seed = fighter.seed &+ UInt64(n) &* 3
                let life = (time * (0.07 + 0.05 * ColosseumMath.chance(seed, 1)) + ColosseumMath.chance(seed, 2)).truncatingRemainder(dividingBy: 1)
                let x = isle.cell.x + isle.cell.width * ColosseumMath.chance(seed, 3) + sin(time * 0.6 + Double(n)) * 12 * k
                let y = isle.stage.y + isle.stage.height * (0.10 + 0.86 * life)
                let dot = (3.2 + 3.4 * ColosseumMath.chance(seed, 4)) * k
                canvas.light(.light, .glow, x, y, dot, dot, tint: Light(0.75, 0.86, 1), alpha: 0.75 * sin(life * .pi) * come)
            }
        case .ghost:
            canvas.put(
                .fog, isle.stage.midX, isle.ground - size * 0.30, isle.cell.width, size * 1.10, kind: 2, seed: Double(isle.slot) * 3.1,
                color: Four(0.42, 0.50, 0.60, 0.58 * Float(come)))
        case .knockout:
            guard !isStill else { return }
            for n in 0..<7 {
                let life = (time * 0.20 + Double(n) / 7).truncatingRemainder(dividingBy: 1)
                let wide = size * (0.22 + 0.55 * life)
                canvas.put(
                    .smoke, home.x + sin(life * 4 + Double(n)) * size * 0.16, home.y - size * (0.20 + 1.15 * life), wide, wide, seed: Double(n) * 2.1,
                    color: Four(0.20, 0.18, 0.18, Float(0.55 * sin(life * .pi) * come)))
            }
            canvas.lamp(home.x, home.y - size * 0.1, size * 2.4, size * 1.6, tint: Self.glow(palette.failed), gain: 0.32 * come)
        case .frozen:
            beacon(isle, fighter, come)
        case .victory:
            canvas.light(
                .backLight, .shaft, home.x, home.y - size * 0.95, size * 1.5, size * 2.2, seed: 2, tint: Light(1, 0.90, 0.62), alpha: 0.34 * come)
            canvas.lamp(home.x, home.y - size * 0.5, size * 4, size * 3.2, tint: Light(1, 0.84, 0.5), gain: 0.42 * come)
        case .fighting, .tending, .bowing:
            break
        }
    }

    private mutating func storm(_ isle: ColosseumLayout.Isle, _ fighter: ColosseumFighter, _ come: Double) {
        let size = isle.size, home = isle.home
        let top = max(isle.stage.y + size * 0.16, home.y - size * 1.62)
        for n in 0..<7 {
            let place = Double(n) - 3
            let sway = isStill ? 0 : sin(time * 0.7 + Double(n) * 1.3) * size * 0.03
            let wide = size * (0.66 - 0.055 * abs(place))
            canvas.put(
                .smoke, home.x + place * size * 0.21 + sway, top + size * 0.035 * place * place * 0.5, wide, wide * 0.72, seed: Double(n) * 1.9,
                color: Four(0.17, 0.20, 0.27, Float(0.88 * come)))
        }
        guard !isStill else { return }
        for n in 0..<14 {
            let seed = fighter.seed &+ UInt64(n)
            let life = (time * 1.5 + ColosseumMath.chance(seed, 2)).truncatingRemainder(dividingBy: 1)
            let x = home.x + (ColosseumMath.chance(seed, 3) - 0.5) * size * 1.35
            let y = top + size * 0.2 + (home.y - top - size * 0.2) * life
            canvas.light(.light, .streak, x, y, size * 0.17, size * 0.022, turn: 1.50, tint: Light(0.55, 0.70, 0.95), alpha: 0.42 * come)
        }
        let beat = floor(time * 0.55 + ColosseumMath.chance(fighter.seed, 9))
        let since = time * 0.55 + ColosseumMath.chance(fighter.seed, 9) - beat
        if since < 0.10 {
            let x = home.x + (ColosseumMath.chance(fighter.seed &+ UInt64(beat), 4) - 0.5) * size * 0.8
            let flash = 1 - since / 0.10
            canvas.light(
                .light, .bolt, x, (top + home.y) / 2, home.y - top, size * 0.34, turn: 1.57, seed: beat, tint: Light(0.70, 0.82, 1), alpha: flash * come * flares)
            canvas.lamp(x, top, size * 6, size * 5, tint: Light(0.6, 0.75, 1), gain: 0.9 * flash * come * flares)
        }
    }

    /// Somebody waits on the person: a light from its crystal to the sky and rings running out from
    /// its feet, quicker the longer it has waited.
    private mutating func beacon(_ isle: ColosseumLayout.Isle, _ fighter: ColosseumFighter, _ come: Double) {
        let size = isle.size, home = isle.home
        let tint = Self.glow(palette.ink(for: fighter.tile.state))
        let hurry = fighter.tile.state == .needsYou(.overdue) ? 1.7 : (fighter.tile.state == .needsYou(.waiting) ? 1.25 : 0.85)
        let tall = home.y - size * 0.4 - isle.stage.y + size * 0.5
        canvas.light(
            .farLight, .shaft, home.x, home.y - size * 0.4 - tall / 2, size * 1.1, tall, seed: 1, tint: tint, alpha: 0.80 * come)
        canvas.lamp(home.x, home.y - size * 0.5, size * 5, size * 4.2, tint: tint, gain: 0.55 * come)
        guard !isStill else { return }
        for n in 0..<2 {
            let life = (time * 0.42 * hurry + Double(n) * 0.5).truncatingRemainder(dividingBy: 1)
            canvas.light(
                .backLight, .ring, home.x, home.y, size * (0.7 + 1.9 * life), size * (0.7 + 1.9 * life) * 0.27, tint: tint,
                alpha: (1 - life) * 0.8 * come, a: Four(0.035, 0, 0, 0))
        }
    }

    /// Nothing runs: a camp fire on the one island, and the stars.
    mutating func camp() {
        guard let stand = stands[0] else { return }
        let isle = stand.isle
        let (alive, drop) = stand.presence(at: time)
        let k = isle.unit, x = isle.cell.midX, y = isle.back(0.30) + drop
        let pixel = Float(k * screen.scale)
        canvas.put(.shade, x, y + 2 * k, 170 * k, 30 * k, color: Four(0, 0, 0, 0.55 * Float(alive)))
        sleep(on: isle, alive: alive, drop: drop)
        for n in 0..<7 {
            let turn = Double(n) / 7 * 2 * .pi
            canvas.put(
                .stone, x + cos(turn) * 52 * k, y + sin(turn) * 9 * k, 20 * k, 13 * k, turn: 0.1 * sin(turn * 3), color: Four(0, 0, 0, Float(alive)),
                a: Four(0, 0, Float(n), 0.8), b: Four(pixel * 0.6, 0, 0, 0))
        }
        for (n, wide) in [66.0, 92, 58].enumerated() {
            let tall = [104.0, 138, 92][n] * k * alive
            canvas.put(
                .flame, x + (Double(n) - 1) * 17 * k, y - tall / 2 + 6 * k, wide * k, tall, seed: Double(n) * 3.3, color: Four(1.0, 0.36, 0.05, Float(alive)),
                a: Four(0.62, isStill ? 0.2 : 0.85, 0, 0), b: Four(1.0, 0.66, 0.16, 0))
        }
        let flicker = isStill ? 1 : 1 + 0.08 * sin(time * 8.1) + 0.06 * sin(time * 13.3)
        canvas.lamp(x, y - 60 * k, 1100 * k, 760 * k, tint: Light(1, 0.45, 0.12), gain: 0.85 * flicker * alive, falloff: 7)
        guard !isStill else { return }
        for n in 0..<22 {
            let seed = UInt64(n) &* 13
            let life = (time * (0.18 + 0.12 * ColosseumMath.chance(seed, 1)) + ColosseumMath.chance(seed, 2)).truncatingRemainder(dividingBy: 1)
            let drift = (ColosseumMath.chance(seed, 3) - 0.5) * 60 * k + sin(life * 6 + Double(n)) * 18 * k * life
            canvas.light(
                .light, .glow, x + drift, y - 40 * k - life * 230 * k, 6 * k, 6 * k, tint: Light(1, 0.58, 0.20), alpha: (1 - life) * alive)
        }
    }

    /// Those who are back, asleep on both sides of the fire, the newest nearest to it.
    private mutating func sleep(on isle: ColosseumLayout.Isle, alive: Double, drop: Double) {
        let campers = campers
        guard !campers.isEmpty else { return }
        let k = isle.unit, near = 66 * k
        let side = Double((campers.count + 1) / 2)
        let size = min(isle.size * 0.62, (isle.cell.width / 2 - near - 30 * k) / side * 0.96)
        for (n, chip) in campers.enumerated() {
            let left = n % 2 == 0, step = Double(n / 2)
            let away = near + size * (0.56 + step * 1.04)
            let breath = isStill ? 0 : sin(time * 1.15 + Double(n) * 1.7) * 0.022
            let x = isle.cell.midX + (left ? -away : away), foot = isle.home.y + drop + (step == 0 ? 0 : -isle.lawn * 0.16)
            let tall = size * (0.93 + breath)
            canvas.put(.shade, x, foot, size * 0.98, size * 0.15, color: Four(0, 0, 0, 0.55 * Float(alive)))
            let room = ColosseumFaceSheet.room, share = casting.share(in: sheet.cell(n))
            let ghost = chip.outcome == .failed ? 0.5 : (chip.outcome == .done ? 0.08 : 0.25)
            canvas.put(
                .face, x, foot - tall / 2, size * (1.02 - breath * 0.7) * room, tall * room, turn: left ? 0.05 : -0.05, seed: Double(share ?? 1),
                color: Four(1, 1, 1, Float(alive)),
                a: sheet.region(sheet.cell(n), flipped: !left),
                b: Four(share == nil ? Float(max(0.6, size * screen.scale / 150)) : -1, left ? 1 : -1, Float(ghost), 0))
        }
    }
}
