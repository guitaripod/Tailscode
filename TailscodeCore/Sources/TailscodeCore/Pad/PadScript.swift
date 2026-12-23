import Foundation

/// A pad played from a line of text, so that everything a hand can do can be done where no pad is plugged in:
/// in the tests, in a simulator and on a display nobody sees. It goes in where the hardware does, so all that
/// comes after it is what a real pad goes through.
///
/// `down*3 a wait:0.5 hold:a:1.2 l1+a ls:0.8:0:0.5 rs:0:-1:1.5 l2:0.7:1 shot:home` presses the cross down
/// three times and then a, waits, holds a, presses a with l1 down, pushes the left stick right and the right
/// one towards the hand, pulls the left trigger seven tenths of the way, and names a moment.
public struct PadScript: Sendable {
    private enum Touch: Sendable {
        case buttons(PadButtons)
        case stick(PadSide, PadStick)
        case trigger(PadButton, Double)
    }

    private struct Span: Sendable {
        let from, to: TimeInterval
        let touch: Touch
    }

    private var spans: [Span] = []
    /// The moments that have a name, and when each comes.
    public private(set) var marks: [(name: String, at: TimeInterval)] = []
    public private(set) var lasts: TimeInterval = 0

    /// How long a tap is down, and how long a hand waits before the next.
    static let tap: TimeInterval = 0.07
    static let rest: TimeInterval = 0.19

    /// Reads a line, or tells which word of it means nothing.
    public static func parse(_ line: String) -> Result<PadScript, Unread> {
        var script = PadScript()
        for word in line.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init) {
            let counted = word.split(separator: "*").map(String.init)
            let times = counted.count == 2 ? Int(counted[1]) ?? 0 : 1
            guard times > 0, let first = counted.first else { return .failure(Unread(word: word)) }
            for _ in 0..<times where !script.add(first) { return .failure(Unread(word: word)) }
        }
        return .success(script)
    }

    public struct Unread: Error, Equatable, Sendable {
        public let word: String
    }

    /// What the hardware says this long after the script began.
    public func reading(at time: TimeInterval, clock: TimeInterval) -> PadReading {
        var reading = PadReading(time: clock)
        for span in spans where time >= span.from && time < span.to {
            switch span.touch {
            case .buttons(let buttons): reading.down.formUnion(buttons)
            case .stick(.left, let stick): reading.left = stick
            case .stick(.right, let stick): reading.right = stick
            case .trigger(.l2, let travel): reading.l2 = travel
            case .trigger(_, let travel): reading.r2 = travel
            }
        }
        return reading
    }

    /// Everything the hardware would have said by itself, whenever something about it changed.
    public func readings(from clock: TimeInterval = 0) -> [PadReading] {
        let times = Set(spans.flatMap { [$0.from, $0.to] }).sorted()
        return times.map { reading(at: $0, clock: clock + $0) }
    }

    private mutating func add(_ word: String) -> Bool {
        let parts = word.split(separator: ":").map(String.init)
        let numbers = parts.dropFirst().compactMap(Double.init)
        switch parts.first {
        case "wait" where numbers.count == 1: lasts += numbers[0]
        case "shot" where parts.count == 2: marks.append((parts[1], lasts))
        case "hold" where parts.count == 3 && numbers.count == 1:
            guard let button = PadButton(rawValue: parts[1]) else { return false }
            touch([button], for: numbers[0])
        case "ls" where numbers.count == 3, "rs" where numbers.count == 3:
            span(.stick(parts[0] == "ls" ? .left : .right, PadStick(x: numbers[0], y: numbers[1])), for: numbers[2])
        case "l2" where numbers.count == 2, "r2" where numbers.count == 2:
            span(.trigger(parts[0] == "l2" ? .l2 : .r2, numbers[0]), for: numbers[1])
        default:
            let buttons = word.split(separator: "+", omittingEmptySubsequences: false).map { PadButton(rawValue: String($0)) }
            guard !buttons.isEmpty, parts.count == 1, !buttons.contains(nil) else { return false }
            touch(buttons.compactMap { $0 }, for: Self.tap)
        }
        return true
    }

    /// Several buttons go down one after the other and come up together, the last of them being the one that is
    /// meant.
    private mutating func touch(_ buttons: [PadButton], for seconds: TimeInterval) {
        for (index, button) in buttons.enumerated() {
            let from = lasts + Double(index) * 0.03
            let to = lasts + Double(buttons.count - 1) * 0.03 + seconds
            let touch: Touch = button == .l2 || button == .r2 ? .trigger(button, 1) : .buttons(PadButtons(button))
            spans.append(Span(from: from, to: to, touch: touch))
        }
        lasts += Double(buttons.count - 1) * 0.03 + seconds + Self.rest
    }

    private mutating func span(_ touch: Touch, for seconds: TimeInterval) {
        spans.append(Span(from: lasts, to: lasts + seconds, touch: touch))
        lasts += seconds + Self.rest
    }

    /// The pad a script is played on.
    public static func pad(_ kind: PadKind = .xbox) -> PadIdentity {
        PadIdentity(
            id: "script", name: "\(kind.title) (script)", kind: kind, buttons: PadButtons(PadButton.allCases),
            battery: PadBattery(level: 0.72, isCharging: false), canRumble: true)
    }
}

/// Plays a line of text as a hand would, no faster than the machine keeps up with.
public struct PadPlayer {
    /// How long there is between two readings at most, as far as the pad and the app can tell.
    private static let step: TimeInterval = 0.016
    private let script: PadScript
    private let began = PadClock.now
    private var passed: TimeInterval = 0
    private var played: TimeInterval = 0
    private var marks: ArraySlice<(name: String, at: TimeInterval)>
    private var looked = ProcessInfo.processInfo.systemUptime

    public init(_ script: PadScript) {
        self.script = script
        marks = script.marks[...]
    }

    /// Lets time pass and says what the pad reads now, or `nil` once the line is played. A moment with a name is
    /// never gone past before `mark` has told it, and what is pressed next is not down in it.
    public mutating func next(isResting: Bool = false) -> PadReading? {
        let now = ProcessInfo.processInfo.systemUptime, far = min(Self.step, now - looked)
        looked = now
        passed += far
        if !isResting { played = min(played + far, marks.first?.at ?? .infinity) }
        guard played < script.lasts + 0.05 else {
            PadClock.stand(at: nil)
            return nil
        }
        PadClock.stand(at: began + passed)
        return script.reading(at: isResting || marks.first?.at == played ? played.nextDown : played, clock: began + passed)
    }

    /// The next moment of the line that has a name and has been reached.
    public mutating func mark() -> String? {
        guard let next = marks.first, next.at <= played else { return nil }
        marks = marks.dropFirst()
        return next.name
    }
}
