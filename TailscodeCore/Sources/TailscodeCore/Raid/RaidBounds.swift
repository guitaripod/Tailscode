import Foundation

/// How far the skin that hangs on one joint reaches from it, where the figure was carved.
struct RaidSpan: Sendable, Equatable {
    var middle: RaidPlace
    var half: RaidPlace

    /// Adds the corners of it, wherever its joint takes it.
    func add(_ frame: RaidFrame, to out: inout [RaidPlace]) {
        let at = frame.apply(middle)
        let a = RaidPlace(frame.x.x, frame.y.x, frame.z.x) * half.x, b = RaidPlace(frame.x.y, frame.y.y, frame.z.y) * half.y
        let c = RaidPlace(frame.x.z, frame.y.z, frame.z.z) * half.z
        let low = at - c, high = at + c
        out.append(low - a - b)
        out.append(low + a - b)
        out.append(low - a + b)
        out.append(low + a + b)
        out.append(high - a - b)
        out.append(high + a - b)
        out.append(high - a + b)
        out.append(high + a + b)
    }

    /// The reach of every joint of a skin; nil for one that nothing hangs on.
    static func of(_ corners: ColosseumBytes, joints: [RaidFigure.Joint], extent: Float) -> [RaidSpan?] {
        var low = [RaidPlace](repeating: RaidPlace(repeating: .infinity), count: joints.count), high = [RaidPlace](repeating: RaidPlace(repeating: -.infinity), count: joints.count)
        for corner in stride(from: 0, to: corners.count, by: ColosseumMold.stride) {
            func number(_ n: Int) -> Float { Float(corners.base.loadUnaligned(fromByteOffset: corner + n * 2, as: Int16.self)) / 32767 * extent }
            let place = RaidPlace(number(0), number(1), number(2))
            for n in 0..<4 where corners.base.load(fromByteOffset: corner + ColosseumMold.bones + 4 + n, as: UInt8.self) > 0 {
                let bone = Int(corners.base.load(fromByteOffset: corner + ColosseumMold.bones + n, as: UInt8.self)), off = place - joints[bone].place
                low[bone] = pointwiseMin(low[bone], off)
                high[bone] = pointwiseMax(high[bone], off)
            }
        }
        return joints.indices.map { low[$0].x <= high[$0].x ? RaidSpan(middle: (low[$0] + high[$0]) * 0.5, half: (high[$0] - low[$0]) * 0.5) : nil }
    }
}

/// A box on a screen or on the ground, from its lowest corner to its highest.
struct RaidBox: Sendable, Equatable {
    var low: SIMD2<Float>
    var high: SIMD2<Float>

    var size: SIMD2<Float> { high - low }
    var middle: SIMD2<Float> { (low + high) * 0.5 }
    var area: Float { max(0, size.x) * max(0, size.y) }

    func grown(by margin: Float) -> RaidBox { RaidBox(low: low - margin, high: high + margin) }
    func cut(to other: RaidBox) -> RaidBox { RaidBox(low: pointwiseMax(low, other.low), high: pointwiseMin(high, other.high)) }

    /// The least that holds all of `places`.
    init?(around places: some Sequence<SIMD2<Float>>) {
        low = SIMD2(repeating: .infinity)
        high = SIMD2(repeating: -.infinity)
        for place in places {
            low = pointwiseMin(low, place)
            high = pointwiseMax(high, place)
        }
        guard low.x <= high.x, low.y <= high.y else { return nil }
    }

    init(low: SIMD2<Float>, high: SIMD2<Float>) {
        self.low = low
        self.high = high
    }
}

extension RaidRig {
    /// Every place a corner of the skin can be no further out than, with the joints at `frames`: a corner is always
    /// somewhere between where each of its joints would take it.
    func hull(_ frames: [RaidFrame]) -> [RaidPlace] {
        var out: [RaidPlace] = []
        out.reserveCapacity(frames.count * 8)
        for (reach, frame) in zip(figure.reaches, frames) { reach?.add(frame, to: &out) }
        return out
    }
}

extension RaidCamera {
    /// The pixels all of `hull` is seen in; nil when some of it is too near to be seen whole.
    func covers(_ hull: [RaidPlace]) -> RaidBox? {
        guard hull.allSatisfy({ depth($0) > Self.near }) else { return nil }
        return RaidBox(around: hull.lazy.map { let at = sees($0); return SIMD2(at.x, at.y) })
    }

    /// The least of the screen that holds a disc of the ground, `radius` round the middle of the pit.
    func holds(disc radius: Float) -> RaidBox {
        let middle = -eye, deep = middle.dot(forward), aside = middle.dot(right), far = (deep * deep + aside * aside).squareRoot()
        var box = RaidBox(low: SIMD2(0, center.y), high: size)
        box.low.y = center.y + eye.y * focal / (deep + radius)
        if deep - radius > Self.near { box.high.y = center.y + eye.y * focal / (deep - radius) }
        if far > radius {
            let way = atan2(aside, deep), half = asin(radius / far)
            if way - half > -1.5 { box.low.x = center.x + focal * tan(way - half) }
            if way + half < 1.5 { box.high.x = center.x + focal * tan(way + half) }
        }
        return box.grown(by: 2).cut(to: RaidBox(low: SIMD2(), high: size))
    }

    /// The largest box of the screen in which there is nothing but a disc of the ground, `radius` round the middle of
    /// the pit: a disc seen from outside it has no hollows, so a box is in it when its corners are.
    func fills(disc radius: Float) -> RaidBox? {
        let middle = -eye, deep = middle.dot(forward), aside = middle.dot(right), all = holds(disc: radius), steps = 14
        guard deep > radius, all.size.y > 8, all.size.x > 8 else { return nil }
        /// What of one row of the screen is the disc.
        func row(_ y: Float) -> (from: Float, to: Float)? {
            guard y > center.y + 1 else { return nil }
            let away = eye.y * focal / (y - center.y), off = away - deep, half = radius * radius - off * off
            guard half > 0 else { return nil }
            let unit = focal / away
            return (max(0, center.x + (aside - half.squareRoot()) * unit), min(size.x, center.x + (aside + half.squareRoot()) * unit))
        }
        let rows = (0...steps).map { all.low.y + all.size.y * Float($0) / Float(steps) }, spans = rows.map(row)
        var best: RaidBox?
        for (n, top) in spans.enumerated() {
            guard let top else { continue }
            for (m, foot) in spans.enumerated().dropFirst(n + 1) {
                guard let foot else { continue }
                let box = RaidBox(low: SIMD2(max(top.from, foot.from), rows[n]), high: SIMD2(min(top.to, foot.to), rows[m]))
                if box.size.x > 0, box.area > best?.area ?? 0 { best = box }
            }
        }
        return best
    }
}

/// What of the picture the boss is drawn in it is drawn in now: as much of it as the boss and its glow are seen in,
/// moved to the picture's first corner, so that nothing is spent on the rest.
struct RaidRoom: Sendable, Equatable {
    /// Where that is in the whole picture, as shares of it.
    var part = RaidBox(low: SIMD2(), high: SIMD2(1, 1))
    /// How many pixels of the picture it is.
    var width = 0
    var height = 0

    init() {}

    /// `seen` is where the boss is on the screen and `reach` how far its glow goes from it there; without the first
    /// all of `box` is taken. `whole` is how large the picture of it is.
    init(of seen: RaidBox?, in box: (x: Int, y: Int, width: Int, height: Int), _ whole: (width: Int, height: Int), reach: Float) {
        (width, height) = whole
        let size = SIMD2(Float(whole.width), Float(whole.height)), from = SIMD2(Float(box.x), Float(box.y)), scale = size / SIMD2(Float(box.width), Float(box.height))
        guard let seen else { return }
        let near = seen.grown(by: reach), taken = RaidBox(low: (near.low - from) * scale, high: (near.high - from) * scale).cut(to: RaidBox(low: SIMD2(), high: size))
        let low = taken.low.rounded(.down), high = taken.high.rounded(.up)
        guard high.x - low.x >= 8, high.y - low.y >= 8 else { return }
        part = RaidBox(low: low / size, high: high / size)
        (width, height) = (Int(high.x - low.x), Int(high.y - low.y))
    }

    /// What takes a corner to its place here, given what takes it to its place in the whole picture.
    func crop(_ whole: SIMD4<Float>) -> SIMD4<Float> { SIMD4(whole.x, whole.y, whole.z - 2 * part.low.x, whole.w + 2 * part.low.y) }
}

extension RaidCamera {
    /// How far in from its rim a disc of the ground is not yet all there, where that is widest.
    func seam(of radius: Float) -> Float {
        let far = (eye.x * eye.x + eye.z * eye.z).squareRoot() + radius + eye.y
        return far / focal * 1.4 * 0.75 + 0.01
    }
}
