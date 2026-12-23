import Foundation

/// The voice drawn as a ribbon across the box, for a take whose words wait until it ends: one bar
/// every `pitch` seconds holding the loudest moment it covered, the newest at the trailing end,
/// sliding toward the leading end between bars so the ribbon flows instead of stepping.
///
/// The bars wear the two inks the words would have worn. A bar heard before the engine last caught
/// a word is caught and dries into ink; the bars after it are still being heard and stay lit. While
/// someone talks the lit head follows the voice, and a pause dries the ribbon to its tip: the take
/// is being understood, without a word to read.
public struct DictationWave: Sendable, Equatable {
    public struct Bar: Sendable, Equatable {
        public let height: Double
        public let caught: Bool

        public init(height: Double, caught: Bool) {
            self.height = height
            self.caught = caught
        }
    }

    public static let pitch: TimeInterval = 0.06
    public static let floor = 0.1
    /// How long the ribbon takes to sink to its floor once the take stops listening.
    public static let sinkDuration: TimeInterval = 0.22

    public let capacity: Int
    private var levels: [Double] = []
    private var serials: [Int] = []
    private var serial = 0
    private var caughtSerial = -1
    private var peak = 0.0
    private var nextAt: TimeInterval?
    private var words = 0

    public init(capacity: Int = 160) {
        self.capacity = max(1, capacity)
    }

    /// Takes the loudness read this frame, `0...1`, and how many words the take holds so far. A
    /// frame that lands past a bar's end closes that bar, and the next one, until the ribbon has
    /// caught up with the clock.
    public mutating func feed(level: Double, words: Int, at time: TimeInterval) {
        let clamped = Self.clamped(level)
        guard let due = nextAt else {
            nextAt = time + Self.pitch
            peak = clamped
            self.words = words
            return
        }
        peak = max(peak, clamped)
        var next = due
        var closed = 0
        while time >= next, closed < capacity {
            append(peak)
            peak = clamped
            next += Self.pitch
            closed += 1
        }
        if time >= next { next = time + Self.pitch }
        nextAt = next
        if words > self.words {
            self.words = words
            caughtSerial = serial
        }
    }

    /// The number of the bar still being heard, which is how many have closed since the take began.
    public var newest: Int { serial }

    /// When bar 0 opened, on the clock the bars are closing by: bar `n` opens `n` pitches after it. A
    /// take that stalled for longer than the ribbon remembers starts counting from a later moment, and
    /// this moves with it.
    public var origin: TimeInterval? { nextAt.map { $0 - Double(serial + 1) * Self.pitch } }

    /// Every bar up to this number has been caught, and none are before the first word is.
    public var caughtThrough: Int { caughtSerial }

    /// Bar `number` counted from the take's start, for a ribbon that keeps each bar where it was put
    /// and slides them all together: the one still being heard is as tall as what it has heard so far.
    /// Nil past either end of what is remembered.
    public func bar(_ number: Int) -> Bar? {
        if number == serial {
            return nextAt == nil ? nil : Bar(height: Self.height(peak, serial: serial), caught: number <= caughtSerial)
        }
        guard let first = serials.first, number >= first, number < serial else { return nil }
        return Bar(height: Self.height(levels[number - first], serial: number), caught: number <= caughtSerial)
    }

    /// The `count` bars a ribbon draws, oldest first and newest last. History the take does not
    /// have yet is a quiet floor, already dry.
    public func bars(count: Int) -> [Bar] {
        guard count > 0 else { return [] }
        let shown = min(count, levels.count)
        let quiet = Bar(height: Self.floor, caught: true)
        var result = [Bar](repeating: quiet, count: count - shown)
        result.reserveCapacity(count)
        for index in (levels.count - shown)..<levels.count {
            result.append(Bar(height: Self.height(levels[index], serial: serials[index]), caught: serials[index] <= caughtSerial))
        }
        return result
    }

    /// The same bars sinking to the floor as the take stops listening, `progress` from 0 to 1.
    public func bars(count: Int, sinking progress: Double) -> [Bar] {
        let sink = Self.clamped(progress)
        guard sink > 0 else { return bars(count: count) }
        let eased = 1 - (1 - sink) * (1 - sink)
        return bars(count: count).map { bar in
            Bar(height: bar.height - (bar.height - Self.floor) * eased, caught: true)
        }
    }

    /// How far the ribbon has slid toward its next bar, in `0..<1` of a bar's pitch.
    public func glide(at time: TimeInterval) -> Double {
        guard let nextAt else { return 0 }
        let left = (nextAt - time) / Self.pitch
        return min(max(1 - left, 0), 0.999)
    }

    /// How many bars a ribbon `width` wide holds at `pitch` per bar, one extra so the glide never
    /// shows a gap at the leading end.
    public static func count(width: Double, pitch: Double) -> Int {
        guard width.isFinite, pitch > 0, width > 0 else { return 0 }
        return Int((width / pitch).rounded(.up)) + 1
    }

    /// A bar's height in `0...1`: the loudness lifted so quiet speech still reads, and nudged per
    /// bar so a steady voice is not drawn as a flat block.
    static func height(_ level: Double, serial: Int) -> Double {
        let voiced = pow(clamped(level), 0.7)
        let nudge = 0.84 + 0.16 * grain(serial)
        return min(1, floor + (1 - floor) * voiced * nudge)
    }

    private static func grain(_ serial: Int) -> Double {
        let value = sin(Double(serial) * 12.9898) * 43758.5453
        return value - value.rounded(.down)
    }

    private mutating func append(_ level: Double) {
        levels.append(level)
        serials.append(serial)
        serial += 1
        if levels.count > capacity {
            levels.removeFirst(levels.count - capacity)
            serials.removeFirst(serials.count - capacity)
        }
    }

    private static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}
