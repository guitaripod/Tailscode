import Foundation

extension RaidScene {
    /// Everything that is read, over everything that moves: the plates of the army, the boss's name and what
    /// is left of it, and the buttons.
    mutating func words() {
        guard board.page != nil else { return }
        board.time = time
        board.canvas.clear()
        board.canvas.scale = scale
        board.canvas.shift = ColosseumPoint(x: 0, y: 0)
        if board.screen.isGlimpse {
            strength()
        } else {
            boss(at: time)
            verdict()
            board.read()
        }
        canvas.take(board.canvas, [.plate, .glyph, .word, .overPlate, .overGlyph, .overWord], on: .page)
        let depth = 1 - (1 - board.dim) * Double(board.look.exposure)
        guard depth > 0.004 else { return }
        canvas.stand(
            .top, .veil, textures: (.frame, .frame, .grit), camera.size.x / 2, camera.size.y / 2, camera.size.x, camera.size.y, color: Four(0.02, 0.012, 0, Float(depth)))
    }

    /// How large what is kept under `key` is when it is written, in points; nothing when it was never set.
    private func measure(_ key: String) -> (width: Double, height: Double)? {
        board.page?.callouts[key].map { ($0.measure.width, $0.measure.height) }
    }

    /// Writes words that were set beforehand, `at` being the middle of them, or their beginning or their end.
    private mutating func say(
        _ key: String, x: Double, y: Double, from: Double = 0.5, size: Double = 1, alpha: Double, tint: Light = Light(1, 1, 1), on layer: RaidLayer = .page
    ) {
        guard alpha > 0.004, let page = board.page, let region = page.callouts[key] else { return }
        let points = board.screen.scale, wide = Double(region.width) * size, tall = Double(region.height) * size
        let left = x * points - region.measure.width * points * size * from - Double(ColosseumSheet.pad) * size
        let middle = SIMD2(left + wide / 2, y * points)
        let at = size == 1 ? SIMD2((middle.x - wide / 2).rounded() + wide / 2, (middle.y - tall / 2).rounded() + tall / 2) : middle
        canvas.stand(
            layer, .word, textures: (.words, .frame, .frame), Float(at.x), Float(at.y), Float(wide), Float(tall), color: Four(tint, Float(alpha)),
            a: region.share(of: page.sheet))
    }

    /// How much of the boss is left, along the foot of a small window.
    private mutating func strength() {
        guard battle.isFighting || battle.stage == .entering else { return }
        let grow = battle.stage == .entering ? ColosseumMath.easeOut((time - battle.since - 0.7) / 1.1) : 1
        gauge(sight.life, full: battle.life * grow, lags: max(battle.life, lag) * grow, tint: mood.glow, alpha: grow, flows: 1, parts: 1)
    }

    /// The name of the one that is fought, its life in three parts, its patience, and what it is about to do.
    private mutating func boss(at time: Double) {
        let points = Float(board.screen.scale), glow = mood.glow
        guard battle.stage != .camp else {
            let come = ColosseumMath.smooth((time - battle.since - 0.4) / 0.6)
            say(RaidWord.title(battle.boss), x: sight.title.midX, y: sight.title.midY, alpha: 0.82 * come)
            return say(RaidWord.sealed, x: sight.title.midX, y: sight.life.midY + 4, alpha: 0.9 * come)
        }
        let enters = battle.stage == .entering, wakes = enters && battle.isWoken, shown: Double
        if wakes {
            let left = 1 - ColosseumMath.smooth((time - battle.since) / 0.35)
            say(RaidWord.title(battle.boss), x: sight.title.midX, y: sight.title.midY, alpha: 0.82 * left)
            say(RaidWord.sealed, x: sight.title.midX, y: sight.life.midY + 4, alpha: 0.9 * left)
        }
        switch battle.stage {
        case .entering: shown = ColosseumMath.smooth((time - battle.since - 0.5) / 0.5)
        case .spoils: shown = 1 - ColosseumMath.smooth((time - battle.since) / 0.3)
        default: shown = 1
        }
        guard shown > 0.004 else { return }
        say(RaidWord.title(battle.boss), x: sight.title.x + 1, y: sight.title.midY, from: 0, alpha: shown)
        if enters {
            let long = battle.until - battle.since
            let k = ColosseumMath.smooth((time - battle.since - 0.9) / 0.5) * (1 - ColosseumMath.smooth((time - battle.since - long + 0.6) / 0.5))
            say(RaidWord.epithet(battle.boss), x: sight.life.midX, y: sight.gauge.maxY + 16 * board.screen.textScale, alpha: k)
        }
        let grow = enters ? ColosseumMath.easeOut((time - battle.since - 0.7) / 1.1) : 1
        gauge(sight.life, full: battle.life * grow, lags: max(battle.life, lag) * grow, tint: glow, alpha: shown, flows: 1, parts: 3)
        let isBroken = battle.isBroken && battle.isFighting, left = isBroken ? ColosseumMath.unit((battle.broken.to - time) / max(0.1, battle.broken.to - battle.broken.from)) : battle.gauge
        let gold = isBroken ? Light(1, 0.86, 0.42) : Light(0.96, 0.92, 0.84)
        gauge(sight.gauge, full: left, lags: left, tint: gold, alpha: shown * (isBroken ? 1 : 0.86), flows: isBroken ? 3 : 0.5, parts: 1)
        if isBroken {
            let age = time - battle.broken.from, pop = 1 + 0.7 * exp(-age * 11), alpha = ColosseumMath.unit(age / 0.05) * (1 - ColosseumMath.smooth((age - 1.25) / 0.35))
            say(RaidWord.broken, x: sight.stage.midX * (sight.isWide ? 0 : 1) + (sight.isWide ? sight.title.midX : 0), y: sight.stage.y + sight.stage.height * 0.20, size: isStill ? 1 : pop, alpha: alpha, tint: Light(1, 0.93, 0.70))
        }
        guard let cast = battle.casts.last(where: { time >= $0.begins && time < ($0.lands.last ?? $0.ends) + 0.35 }), battle.isFighting else { return }
        let come = ColosseumMath.smooth((time - cast.begins) / 0.16) * (1 - ColosseumMath.smooth((time - (cast.lands.last ?? cast.ends) - 0.05) / 0.28))
        guard let words = measure(RaidWord.attack(cast.attack.name)) else { return }
        let high = sight.cast.height + 8, box = castBox(words.width + 34), wide = box.width
        canvas.stand(
            .page, .plate, .over, Float(box.midX) * points, Float(box.midY) * points, Float(wide) * points, Float(high) * points, t: 0.2, color: Four(0.03, 0.03, 0.045, Float(0.66 * come)),
            a: Four(Float(high * 0.5) * points, 0, 1, 0))
        let bar = ColosseumRect(x: box.midX - wide / 2 + high * 0.42, y: box.maxY + 1, width: wide - high * 0.84, height: 2.4), share = cast.share(at: time)
        gauge(bar, full: share, lags: share, tint: cast.attack.element.glow * 0.7 + 0.25, alpha: come, flows: 2, parts: 1)
        say(RaidWord.attack(cast.attack.name), x: box.midX, y: box.midY - 1, alpha: come)
    }

    /// Where the name of a blow stands: at the end of the boss's own line when both fit there, so that nothing lies over
    /// a tall one's face, and under its bars when they do not.
    private func castBox(_ words: Double) -> ColosseumRect {
        let title = sight.title, name = measure(RaidWord.title(battle.boss))?.width ?? title.width
        if name + words + 18 <= title.width { return ColosseumRect(x: title.maxX - words, y: title.midY - sight.cast.height / 2, width: words, height: sight.cast.height) }
        let wide = max(words, sight.cast.width * 0.62)
        return ColosseumRect(x: sight.cast.midX - wide / 2, y: sight.cast.y, width: wide, height: sight.cast.height)
    }

    /// One slanted bar with what was just lost of it still showing.
    private mutating func gauge(_ box: ColosseumRect, full: Double, lags: Double, tint: Light, alpha: Double, flows: Float, parts: Int) {
        let points = Float(board.screen.scale), gap = 3.0, wide = (box.width - gap * Double(parts - 1)) / Double(parts)
        for n in 0..<parts {
            let x = box.x + Double(n) * (wide + gap)
            func share(_ k: Double) -> Float { Float(ColosseumMath.unit(k * Double(parts) - Double(n))) }
            canvas.stand(
                .page, .gauge, .over, Float(x + wide / 2) * points, Float(box.midY) * points, Float(wide) * points, Float(box.height) * points, color: Four(tint, Float(alpha)),
                a: Four(share(full), share(lags), share(full) > 0 && share(full) < 1 ? 1 : 0, isStill ? 0 : flows), b: Four(0.55, Float(box.height * 0.28) * points, 1, 0))
        }
    }

    /// What is said once a boss is down: that it is, and what was really done while it stood.
    private mutating func verdict() {
        guard battle.stage == .spoils else { return }
        let age = time - battle.since, long = battle.until - battle.since, gone = 1 - ColosseumMath.smooth((age - long + 0.7) / 0.6)
        let middle = sight.title.midX, top = sight.stage.y + sight.stage.height * (sight.isWide ? 0.24 : 0.20)
        let pop = isStill ? 1 : 1 + 0.5 * exp(-age * 7)
        say(RaidWord.victory, x: middle, y: top, size: pop, alpha: ColosseumMath.unit(age / 0.12) * gone)
        let made = battle.spoils, row = (board.screen.isShort ? 17.0 : 23) * board.screen.textScale, half = min(130 * board.screen.textScale, sight.title.width * 0.44)
        let lines: [(String, String)] = [
            (RaidWord.calls, String(made.calls)), (RaidWord.files, String(made.files)), (RaidWord.commands, String(made.commands)), (RaidWord.turns, String(made.turns)),
            (RaidWord.time, Self.clock(made.seconds)),
        ].filter { $0.0 == RaidWord.calls || $0.0 == RaidWord.time || $0.1 != "0" }
        let first = top + (measure(RaidWord.victory)?.height ?? 40) * 0.5 + row * 0.9
        let points = Float(board.screen.scale), high = row * Double(lines.count) + 16, back = ColosseumMath.smooth((age - 0.6) / 0.3) * gone
        canvas.stand(
            .page, .plate, .over, Float(middle) * points, Float(first + high / 2 - row / 2 - 8) * points, Float(half * 2 + 36) * points, Float(high) * points, t: 0.2,
            color: Four(0.03, 0.03, 0.045, Float(0.60 * back)), a: Four(12 * points, 0, 1, 0))
        for (n, line) in lines.enumerated() {
            let come = ColosseumMath.smooth((age - 0.75 - Double(n) * 0.16) / 0.22) * gone, y = first + Double(n) * row, slide = isStill ? 0 : 10 * (1 - come)
            say(line.0, x: middle - half - slide, y: y, from: 0, alpha: come)
            write(line.1, endingAt: middle + half + slide, y: y, alpha: come)
        }
    }

    /// Writes a number out of figures that were each set once.
    private mutating func write(_ number: String, endingAt x: Double, y: Double, alpha: Double) {
        guard let zero = measure(RaidWord.digit("0")) else { return }
        var at = x
        for figure in number.reversed() {
            let wide = figure == ":" ? zero.width * 0.55 : zero.width + 0.4
            say(RaidWord.digit(figure), x: at - wide / 2, y: y, alpha: alpha)
            at -= wide
        }
    }

    static func clock(_ seconds: Double) -> String {
        let whole = Int(max(0, min(359_999, seconds)))
        return whole >= 3600 ? String(format: "%d:%02d:%02d", whole / 3600, whole / 60 % 60, whole % 60) : String(format: "%d:%02d", whole / 60, whole % 60)
    }
}
