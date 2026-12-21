import Foundation

/// What an effect's colour means, resolved from the wall's palette so the arena is the theme's.
enum ArenaRole: Sendable, Equatable {
    case attack, think, needs, fail, heal, text, dim

    func ink(_ palette: WallPalette) -> WallInk {
        switch self {
        case .attack: return palette.working.lifted(0.12)
        case .think: return palette.thinking.lifted(0.1)
        case .needs: return palette.needs
        case .fail: return palette.failed
        case .heal: return palette.finished
        case .text: return palette.text
        case .dim: return palette.dim
        }
    }
}

/// Words fixed to a moment: a hit's label rising from it, or a slam.
struct ArenaWords: Sendable, Equatable {
    var text: String
    var at: ArenaPoint
    var start: Double
    var duration: Double
    var role: ArenaRole
    var weight: ArenaCallout.Weight

    /// The point size a hit's words are set at for a fighter of `size`.
    static func hitSize(for size: Double) -> Double { max(11, size * 0.2) }

    /// The room one line of words takes, top to bottom.
    static func lineHeight(for size: Double) -> Double { hitSize(for: size) * 1.3 }

    /// How fast a line of words floats up, in points a second; every line of a weight rises at
    /// the same speed, so two lines set apart once stay apart.
    static func rise(for size: Double, weight: ArenaCallout.Weight) -> Double {
        weight == .hit ? size * 0.45 : 0
    }

    /// Where the line stands at `time`, having floated up since it began.
    func y(at time: Double, size: Double) -> Double {
        at.y - max(0, time - start) * Self.rise(for: size, weight: weight)
    }

    /// Roughly how wide a line of `text` is set, without asking a font.
    static func width(of text: String, size: Double) -> Double {
        Double(text.count) * hitSize(for: size) * 0.58
    }

    /// Whether `text` set at `at` from `start` would cover `line` once both are showing.
    static func overlap(_ line: ArenaWords, text: String, at: ArenaPoint, start: Double, size: Double) -> Bool {
        let when = max(line.start, start)
        let rise = rise(for: size, weight: line.weight)
        let mine = at.y - (when - start) * rise
        let theirs = line.y(at: when, size: size)
        let reach = (width(of: text, size: size) + width(of: line.text, size: size)) / 2
        return abs(line.at.x - at.x) < reach && abs(mine - theirs) < lineHeight(for: size)
    }
}

/// One light a move makes, fixed to its moment: a slash, a bolt, the ring of a landing.
struct ArenaSpark: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        case slash, bolt, impact, ring, shock, circle, shard, trail, motes, banner, burst, shatter, flare
    }

    static let cap = 160

    var kind: Kind
    var start: Double
    var duration: Double
    var a: ArenaPoint
    var b: ArenaPoint
    var size: Double
    var role: ArenaRole
    var dir: Double
    var seed: UInt64

    var end: Double { start + duration }

    /// Whether the effect lies under the fighters (the ground's circles, trails and banners).
    var isBehind: Bool {
        switch kind {
        case .circle, .shock, .trail, .banner: return true
        default: return false
        }
    }

    /// The shapes at `time`, in the colour its role names.
    func paints(at time: Double, palette: WallPalette, into out: inout [ArenaPaint]) {
        guard time >= start, time < end else { return }
        let p = (time - start) / duration
        let ink = role.ink(palette)
        let e = 1 - (1 - p) * (1 - p)
        let s = size
        func add(_ shape: ArenaShape, _ alpha: Double, _ color: WallInk? = nil) {
            guard alpha > 0.004 else { return }
            out.append(ArenaPaint(shape: shape, ink: color ?? ink, alpha: min(1, alpha)))
        }
        switch kind {
        case .slash:
            let sweep = min(1, p / 0.35)
            let trail = max(0, (p - 0.3) / 0.7)
            let from = -1.25 + 2.3 * trail, to = -1.25 + 2.3 * sweep
            guard to > from else { return }
            add(.fill(ArenaPath.crescent(a, from: from, to: to, outer: s * 0.58, inner: s * 0.4, dir: dir)), 1 - p * 0.55)
            let tip = ArenaPath.polar(a, angle: to, radius: s * 0.5, dir: dir)
            add(.bloom(x: tip.x, y: tip.y, radius: s * 0.28), (1 - p) * 0.3)
        case .bolt:
            let k = min(1, p / 0.7)
            let head = ArenaPoint.mix(a, b, k)
            let flicker = UInt64(time * 30)
            let path = ArenaPath.zigzag(a, head, jitter: s * 0.08, seed: seed &+ flicker)
            let fade = p < 0.7 ? 1 : 1 - (p - 0.7) / 0.3
            add(.stroke(path, width: s * 0.075), fade * 0.85)
            add(.stroke(path, width: s * 0.025), fade, WallInk.white)
            add(.bloom(x: head.x, y: head.y, radius: s * 0.32), fade * 0.4)
        case .impact:
            add(.ring(x: a.x, y: a.y, radius: s * (0.12 + 0.6 * e), width: s * 0.08 * (1 - p)), 1 - p)
            add(.bloom(x: a.x, y: a.y, radius: s * 0.4), (1 - p) * 0.3)
            for n in 0..<6 {
                let angle = Double(n) / 6 * 2 * .pi + ArenaMath.unit(seed, UInt64(n)) * 0.6
                let reach = s * 0.75 * e
                add(.dot(x: a.x + cos(angle) * reach, y: a.y + sin(angle) * reach, size: s * 0.08 * (1 - p)), 1 - p)
            }
        case .ring:
            add(.ring(x: a.x, y: a.y, radius: s * (0.3 + 0.9 * e), width: s * 0.06 * (1 - p)), 0.85 * (1 - p))
        case .shock:
            add(.stroke(ArenaPath.ellipse(a, rx: s * (0.3 + 1.3 * e), ry: s * (0.08 + 0.3 * e), closed: true),
                width: s * 0.06 * (1 - p)), 0.8 * (1 - p))
        case .circle:
            let glow = sin(p * .pi)
            let r = s * (0.38 + 0.16 * e)
            add(.stroke(ArenaPath.ellipse(a, rx: r, ry: r * 0.28, closed: true), width: s * 0.03), glow * 0.65)
            add(.stroke(ArenaPath.ellipse(a, rx: r * 0.68, ry: r * 0.19, closed: true), width: s * 0.02), glow * 0.5)
            for n in 0..<6 {
                let angle = Double(n) / 6 * 2 * .pi + time * 2.2
                let inner = ArenaPoint(x: a.x + cos(angle) * r * 0.68, y: a.y + sin(angle) * r * 0.19)
                let outer = ArenaPoint(x: a.x + cos(angle) * r, y: a.y + sin(angle) * r * 0.28)
                add(.stroke([inner, outer], width: s * 0.018), glow * 0.55)
            }
            add(.bloom(x: a.x, y: a.y - s * 0.05, radius: r), glow * 0.18)
        case .shard:
            let k = min(1, p / 0.7)
            if k < 1 {
                let head = ArenaPoint.mix(a, b, k)
                add(.fill(ArenaPath.diamond(head, toward: b, length: s * 0.34, width: s * 0.09)), 1)
                add(.bloom(x: head.x, y: head.y, radius: s * 0.16), 0.3)
            } else {
                let q = (p - 0.7) / 0.3
                add(.ring(x: b.x, y: b.y, radius: s * 0.28 * q, width: s * 0.04 * (1 - q)), 1 - q)
            }
        case .trail:
            let k1 = p, k0 = max(0, p - 0.35)
            var points: [ArenaPoint] = []
            for n in 0...8 {
                let k = k0 + (k1 - k0) * Double(n) / 8
                points.append(ArenaPlace.arc(a, b, k: k, height: s * 0.5, facing: 1).point.offset(0, -s * 0.45))
            }
            for (n, point) in points.enumerated() where n.isMultiple(of: 2) {
                let k = Double(n) / Double(points.count - 1)
                add(.bloom(x: point.x, y: point.y, radius: s * (0.2 + 0.25 * k)), 0.16 * k * (1 - p * 0.6))
            }
            add(.stroke(points, width: s * 0.025), 0.22 * (1 - p * 0.6), WallInk.white)
        case .motes:
            for n in 0..<12 {
                let u = ArenaMath.unit(seed, UInt64(40 + n))
                let q = min(1, max(0, p * 1.35 - u * 0.35))
                guard q > 0, q < 1 else { continue }
                let x = a.x + (ArenaMath.unit(seed, UInt64(60 + n)) * 2 - 1) * s * 0.6
                add(.dot(x: x, y: a.y - s * (0.1 + 1.5 * q), size: s * 0.085), sin(q * .pi))
            }
            add(.bloom(x: a.x, y: a.y - s * 0.5, radius: s * 0.9), sin(p * .pi) * 0.3)
        case .banner:
            let alpha = min(1, p / 0.08) * min(1, (1 - p) / 0.2)
            let top = a.offset(0, -s * 1.25)
            add(.stroke([a, top], width: s * 0.045), alpha, palette.text)
            let wave = sin(time * 6) * s * 0.05
            add(.fill([top, top.offset(dir * s * 0.6, s * 0.14 + wave), top.offset(0, s * 0.3)]), alpha)
        case .burst:
            add(.fill(ArenaPath.star(a, points: 9, outer: s * (0.25 + 0.4 * e), inner: s * (0.12 + 0.16 * e), seed: seed)), 1 - p)
            add(.bloom(x: a.x, y: a.y, radius: s * 0.55), (1 - p) * 0.4)
        case .shatter:
            for n in 0..<8 {
                let angle = Double(n) / 8 * 2 * .pi + ArenaMath.unit(seed, UInt64(n)) * 0.5
                let reach = s * 0.95 * e
                let centre = ArenaPoint(x: a.x + cos(angle) * reach, y: a.y + sin(angle) * reach + s * 0.4 * p * p)
                add(.fill(ArenaPath.diamond(centre, toward: a, length: s * 0.2, width: s * 0.09)), 1 - p)
            }
        case .flare:
            add(.bloom(x: a.x, y: a.y, radius: s * (0.6 + 0.9 * e)), 0.4 * (1 - p))
            add(.ring(x: a.x, y: a.y, radius: s * (0.4 + 0.9 * e), width: s * 0.05 * (1 - p)), 0.9 * (1 - p))
        }
    }
}

/// Outlines the arena's effects are cut from, in points of the fight area.
enum ArenaPath {
    /// A point at `angle` radians from straight ahead, `dir` mirroring it to face left.
    static func polar(_ c: ArenaPoint, angle: Double, radius: Double, dir: Double) -> ArenaPoint {
        ArenaPoint(x: c.x + dir * cos(angle) * radius, y: c.y + sin(angle) * radius)
    }

    /// A blade of light swept from `from` to `to`, thickest in its middle.
    static func crescent(_ c: ArenaPoint, from: Double, to: Double, outer: Double, inner: Double, dir: Double)
        -> [ArenaPoint]
    {
        let steps = 10
        var points: [ArenaPoint] = []
        for n in 0...steps {
            let k = Double(n) / Double(steps)
            points.append(polar(c, angle: from + (to - from) * k, radius: outer, dir: dir))
        }
        for n in stride(from: steps, through: 0, by: -1) {
            let k = Double(n) / Double(steps)
            let thin = outer - (outer - inner) * sin(k * .pi)
            points.append(polar(c, angle: from + (to - from) * k, radius: thin, dir: dir))
        }
        return points
    }

    static func ellipse(_ c: ArenaPoint, rx: Double, ry: Double, closed: Bool) -> [ArenaPoint] {
        let steps = 28
        var points = (0..<steps).map { n -> ArenaPoint in
            let angle = Double(n) / Double(steps) * 2 * .pi
            return ArenaPoint(x: c.x + cos(angle) * rx, y: c.y + sin(angle) * ry)
        }
        if closed, let first = points.first { points.append(first) }
        return points
    }

    static func zigzag(_ a: ArenaPoint, _ b: ArenaPoint, jitter: Double, seed: UInt64) -> [ArenaPoint] {
        let length = a.distance(to: b)
        guard length > 0.5 else { return [a, b] }
        let nx = -(b.y - a.y) / length, ny = (b.x - a.x) / length
        let count = 7
        return (0...count).map { n in
            let k = Double(n) / Double(count)
            let base = ArenaPoint.mix(a, b, k)
            guard n > 0, n < count else { return base }
            let shift = (ArenaMath.unit(seed, UInt64(n)) * 2 - 1) * jitter
            return base.offset(nx * shift, ny * shift)
        }
    }

    /// A long diamond pointing along the line toward `toward`.
    static func diamond(_ c: ArenaPoint, toward: ArenaPoint, length: Double, width: Double) -> [ArenaPoint] {
        let d = max(0.001, c.distance(to: toward))
        let ux = (toward.x - c.x) / d, uy = (toward.y - c.y) / d
        let vx = -uy, vy = ux
        return [
            c.offset(ux * length * 0.6, uy * length * 0.6),
            c.offset(vx * width / 2, vy * width / 2),
            c.offset(-ux * length * 0.4, -uy * length * 0.4),
            c.offset(-vx * width / 2, -vy * width / 2),
        ]
    }

    static func star(_ c: ArenaPoint, points: Int, outer: Double, inner: Double, seed: UInt64) -> [ArenaPoint] {
        (0..<(points * 2)).map { n in
            let angle = Double(n) / Double(points * 2) * 2 * .pi
            let jag = n.isMultiple(of: 2) ? outer * (0.75 + 0.25 * ArenaMath.unit(seed, UInt64(n))) : inner
            return ArenaPoint(x: c.x + cos(angle) * jag, y: c.y + sin(angle) * jag)
        }
    }

    /// The crystal a fighter waiting on the person is held in, round its body.
    static func crystal(_ c: ArenaPoint, size: Double) -> [ArenaPoint] {
        let rx = size * 0.62, ry = size * 0.7
        return [
            c.offset(0, -ry), c.offset(rx * 0.78, -ry * 0.5), c.offset(rx, ry * 0.12), c.offset(rx * 0.62, ry * 0.8),
            c.offset(-rx * 0.1, ry), c.offset(-rx * 0.82, ry * 0.62), c.offset(-rx, -ry * 0.05), c.offset(-rx * 0.6, -ry * 0.72),
        ]
    }
}
