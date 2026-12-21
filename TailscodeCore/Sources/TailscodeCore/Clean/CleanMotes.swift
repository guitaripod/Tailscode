import Foundation

/// One mote of a held reply, in the row's own points.
public struct CleanMote: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var radius: Double
    /// 0 to 1, the row's fade already in it.
    public var alpha: Double
    /// 0 is the label's ink, 1 the model's.
    public var tint: Double
    /// How far the mote's light spills past its body, 0 for none.
    public var glow: Double
}

/// The art a held reply is drawn as (`CleanHolding`): a mote for each word held, up to `most`, over
/// the lines the tidied version will take. Each mote is seated once, when its word arrives, in the
/// widest gap the motes before it left (the best of a few seeded candidates), so the field fills
/// evenly as the agent writes, a line that has just been added fills first, and no mote ever moves
/// from its seat. Each has a depth: most are faint pinpricks and a few near ones are larger, spill a
/// little light and drift further, so the block reads as a field rather than a dotted line. A mote
/// that has just arrived flies in from the left, lit, and settles, and a slow light passes through
/// the field in reading order while the agent writes.
///
/// Once a model has the words, the share of motes the tidied version keeps, picked across every
/// moment of the hold by a golden-ratio stride so they stand all over the field, takes the model's
/// ink, swells a little and the light runs through them alone, while the rest dim, shrink and drift up:
/// how much the tidying will leave, said without a number.
///
/// Every client draws the same frame from here and only paints discs; the shader or the canvas
/// decides nothing. Seats and arrivals are remembered here by the reply's key, so a row a client
/// rebuilds on every token carries on exactly where it was.
public enum CleanMotes {
    public static let most = 120
    /// Frames a second while the motes move: they drift a point or two a second, so this is smooth
    /// for a fraction of a display's rate. It divides 60 and 120 exactly, because a display link
    /// rounds a rate that does not up to the next one that does (24 ran at 30 on a ProMotion iPad),
    /// and every frame is a drawable, an encoder and a commit on the main thread whatever it draws.
    public static let tempo = 20
    static let golden = 0.618_033_988_749_895
    static let flight: TimeInterval = 0.55
    static let flyIn = 14.0
    static let settle: TimeInterval = 0.9
    static let wavePeriod: TimeInterval = 2.4
    static let readingPeriod: TimeInterval = 3.4
    static let candidates = 10
    /// How much wider than tall a line is, near enough on every screen, for judging which gap is
    /// widest without knowing the row's size.
    static let aspect = 14.0

    /// The motes at `now` for a row `width` points wide whose lines are `step` points apart.
    /// `still` is a reader who asked for less motion, or a device saving power or running hot:
    /// every mote at rest, in its final ink, nothing that needs a clock, and the row whole from
    /// the moment it may appear, so one frame drawn after `CleanHolding.delay(at:)` stands.
    public static func frame(
        _ holding: CleanHolding, width: Double, step: Double, at now: Date, still: Bool
    ) -> [CleanMote] {
        let count = min(most, max(0, holding.words))
        guard count > 0, width > 0, step > 0 else { return [] }
        let t = now.timeIntervalSince(holding.since)
        let widths = holding.lineWidths
        let record = memory.note(holding, count: count, widths: widths, at: t)
        let fade = still ? (holding.delay(at: now) > 0 ? 0 : 1) : holding.opacity(at: now)
        let kept = holding.isTidying ? Double(holding.expectedWords) / Double(max(1, holding.words)) : 1
        let settled = record.tidyingAt.map { still ? 1 : ease(min(1, max(0, (t - $0) / settle))) } ?? 0
        let wave = record.tidyingAt.map { fract((t - $0) / wavePeriod) } ?? fract(t / readingPeriod)
        let lines = Double(widths.count)
        var motes: [CleanMote] = []
        motes.reserveCapacity(count)
        for index in 0..<count {
            let seat = record.seats[index]
            let unit = seat.units
            let line = min(seat.line, widths.count - 1)
            let depth = unit[0] * unit[0]
            let radius = 0.6 + 1.5 * depth
            var x = min(max(radius, seat.along * width), seat.reach * width - radius)
            var y = (Double(line) + 0.5) * step + (unit[1] - 0.5) * step * 0.34
            let twinkle = still ? 0.8 : 0.62 + 0.38 * (0.5 + 0.5 * sin(t * (0.9 + 0.6 * unit[2]) + unit[3] * 2 * .pi))
            var alpha = (0.28 + 0.4 * depth) * twinkle
            var glow = 0.35 * depth
            var tint = 0.0
            var size = radius
            let lit = still ? 0 : near((Double(line) + seat.along) / lines, wave)
            if !still {
                let reach = 0.5 + depth
                x += sin(t * 0.55 + unit[4] * 2 * .pi) * 1.3 * reach
                y += cos(t * 0.42 + unit[5] * 2 * .pi) * 0.9 * reach
                if record.tidyingAt == nil {
                    alpha += 0.22 * lit
                    glow += 0.5 * lit
                }
                let age = t - record.births[index]
                if age < flight {
                    let flown = ease(max(0, age) / flight)
                    x -= (1 - flown) * flyIn
                    alpha *= flown
                    glow += (1 - flown) * 1.2
                }
            }
            if settled > 0 {
                if fract(Double(index) * golden) < kept {
                    tint = settled
                    size *= 1 + 0.25 * settled
                    alpha = min(1, alpha * (1 + 0.5 * settled) + settled * lit * 0.3)
                    glow += settled * lit * 1.1
                } else {
                    alpha *= 1 - 0.78 * settled
                    y -= settled * (2 + 3 * unit[4])
                    size *= 1 - 0.35 * settled
                }
            }
            motes.append(
                CleanMote(x: x, y: y, radius: size, alpha: min(1, max(0, alpha * fade)), tint: tint, glow: glow))
        }
        return motes
    }

    /// Where a mote sits for good: its line, the share of the column along it, how long that line
    /// was when it was seated, and the draws that set its depth, place within the line's height,
    /// twinkle and drift. The mote keeps clear of the end of its line as the line stood then, never
    /// as it grows, so a word that lengthens the line cannot pull a mote seated at its end.
    fileprivate struct Seat {
        let line: Int
        let along: Double
        let reach: Double
        let units: SIMD8<Double>
    }

    /// The best of `candidates` seeded places inside the lines as they stand: the one furthest
    /// from every mote already seated, so each word lands in the widest gap.
    private static func seat(_ index: Int, of seed: UInt64, widths: [Double], among seated: [Seat]) -> Seat {
        var units = SIMD8<Double>()
        for part in 0..<6 { units[part] = CleanHolding.unit(seed, index * 6 + part) }
        let total = widths.reduce(0, +)
        var best = (line: 0, along: 0.0, room: -1.0)
        for candidate in 0..<candidates {
            let draw = CleanHolding.unit(seed, 100_000 + index * candidates + candidate)
            let (line, along) = place(draw * total, in: widths)
            var room = Double.infinity
            for other in seated {
                let across = (along - other.along) * aspect
                let down = Double(line - other.line)
                room = min(room, across * across + down * down)
            }
            if room > best.room { best = (line, along, room) }
        }
        return Seat(line: best.line, along: best.along, reach: widths[best.line], units: units)
    }

    /// Which line a point along the lines laid end to end falls on, and how far along that line it
    /// is, in the column's share.
    private static func place(_ point: Double, in widths: [Double]) -> (Int, Double) {
        var start = 0.0
        for (line, share) in widths.enumerated() {
            if point < start + share || line == widths.count - 1 { return (line, min(share, point - start)) }
            start += share
        }
        return (0, 0)
    }

    /// How lit a mote at `reading` is by a light standing at `wave`, both places in reading order
    /// that wrap from the end back to the start.
    private static func near(_ reading: Double, _ wave: Double) -> Double {
        let apart = abs(reading - wave)
        return exp(-pow(min(apart, 1 - apart) * 7, 2))
    }

    private static func ease(_ t: Double) -> Double { 1 - pow(1 - t, 3) }

    private static func fract(_ value: Double) -> Double { value - floor(value) }

    private static let memory = Memory()

    /// Where each mote of a reply sits, when it first appeared and when the reply's tidying began,
    /// in seconds from its hold, for the few replies drawn lately: the one drawn longest ago is let
    /// go, never one still on screen, which would lose its tidying clock and jump.
    private final class Memory: @unchecked Sendable {
        struct Record {
            var births: [Double]
            var seats: [Seat]
            var tidyingAt: Double?
        }

        private let lock = NSLock()
        private var records: [String: Record] = [:]
        private var order: [String] = []

        /// Motes already there when a reply is first seen were there before this row: they stand
        /// rather than fly in.
        func note(_ holding: CleanHolding, count: Int, widths: [Double], at t: Double) -> Record {
            lock.withLock {
                if order.last != holding.key {
                    order.removeAll { $0 == holding.key }
                    order.append(holding.key)
                    if order.count > 8 { records[order.removeFirst()] = nil }
                }
                var record = records[holding.key]
                    ?? Record(births: Array(repeating: -.infinity, count: count), seats: [], tidyingAt: nil)
                while record.births.count < count { record.births.append(t) }
                if record.seats.count < count {
                    let seed = CleanHolding.seed(holding.key)
                    while record.seats.count < count {
                        record.seats.append(
                            CleanMotes.seat(record.seats.count, of: seed, widths: widths, among: record.seats))
                    }
                }
                if holding.isTidying, record.tidyingAt == nil { record.tidyingAt = t }
                records[holding.key] = record
                return record
            }
        }
    }
}
