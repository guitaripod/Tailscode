import Foundation

/// The two figures, each in figure units about its own centre with `y` down. A heavier model draws
/// its maker's mark in more motes; `tau` is zero and `sway` is zero when the figure holds still,
/// which leaves every figure in the one pose it is known by.
extension WallEmblemShapes.Pen {
    /// The maker's own mark, its outline traced in motes close enough to read as one line however
    /// much detail the mark has (a knot takes three times the motes a letter does), and never
    /// closer than a few pixels on a small figure: a little sparser for the lightest model, denser
    /// with a halo for the flagship. The outline itself holds still, so it is never rotated out of
    /// the shape it is known by and a wall that draws nodes paints it once; while work goes on a
    /// comet of brighter motes runs round it the way the name turns.
    mutating func trace(_ mark: BrandMark) {
        let spacing = max([0.095, 0.083, 0.074, 0.066][rank], 2.8 / max(1, radius))
        let points = BrandTrace.of(mark, spacing: spacing, cap: 320).points
        guard !points.isEmpty else { return orbit() }
        let size = min([0.064, 0.068, 0.072, 0.078][rank], spacing * 0.8)
        let base = sway > 0 ? 0.78 : 1.1
        for point in points {
            dot(point.x, point.y, size: size, alpha: base, still: true)
        }
        if rank == 3 { ring(1.12, width: 0.012, alpha: 0.45) }
        guard sway > 0 else { return }
        comet(along: points, size: size)
    }

    /// The light running round a traced mark: the motes within a seventh of the outline behind its
    /// head, brightest and largest at the head and fading down the tail.
    private mutating func comet(along points: [BrandTrace.Point], size: Double) {
        let travelled = tau * 0.14
        let head = travelled - travelled.rounded(.down)
        let tail = 0.14
        for point in points {
            let gap = emblem.spin > 0 ? head - point.along : point.along - (1 - head)
            let behind = gap - gap.rounded(.down)
            guard behind < tail else { continue }
            let near = 1 - behind / tail
            dot(point.x, point.y, size: size * (1 + 0.35 * near), alpha: 1.35 * near * near * sway)
        }
    }

    /// Satellites about a nucleus for a model no house claims, as many as the name decides.
    mutating func orbit() {
        dot(0, 0, size: 0.26, alpha: 1.4)
        track(radius: 0.62, bodies: emblem.satellites, size: 0.15, turn: tau * 0.5 * emblem.spin)
        if rank >= 2 {
            track(radius: 1, bodies: max(2, emblem.satellites - 1), size: 0.1, turn: -tau * 0.28 * emblem.spin + 0.6)
        }
    }

    private mutating func track(radius: Double, bodies: Int, size: Double, turn: Double) {
        ring(radius, width: 0.01, alpha: 0.45)
        for body in 0..<bodies {
            let angle = 2 * .pi * Double(body) / Double(bodies) + turn + rnd(0, 4) * 2 * .pi
            for k in 0..<4 {
                let behind = angle - Double(k) * 0.13 * emblem.spin
                dot(
                    cos(behind) * radius, sin(behind) * radius, size: size * (1 - 0.2 * Double(k)),
                    alpha: 1.6 - 0.42 * Double(k))
            }
        }
    }
}
