import Foundation

/// How the hardware's numbers are read: what a stick at rest may still say, how far a push has to go, and
/// how long is long.
public struct PadFeel: Equatable, Sendable {
    /// Under this a stick is at rest. No stick comes back to nought by itself.
    public var rest = 0.14
    /// From here on a stick is pushed all the way.
    public var reach = 0.92
    /// How much a small push is held back for the sake of precision.
    public var power = 1.6
    /// A stick that is to count as the cross has to be pushed this far, and comes loose again under `loose`,
    /// which is less so that a thumb resting on the edge does not chatter.
    public var catches = 0.52
    public var loose = 0.36
    /// How much more a stick has to point another way before the way it goes changes, so a push that is not
    /// quite straight stays straight.
    public var turns = 1.35
    public var triggerDown = 0.45
    public var triggerUp = 0.3
    /// How long a button is down before it counts as held.
    public var hold: TimeInterval = 0.4
    /// How long a direction is held before it goes on by itself, and how far apart the first two of those
    /// moves come. Every one after comes a little sooner, down to `fastest`.
    public var firstRepeat: TimeInterval = 0.34
    public var repeats: TimeInterval = 0.13
    public var hastens = 0.9
    public var fastest: TimeInterval = 0.045

    public init() {}

    /// A feel for a stick that has to be pushed as far as this person wants to push one.
    public init(reach: PadReach) {
        self.reach = reach.reach
        catches = reach.catches
        loose = reach.catches * 0.7
    }

    func pace(of step: Int) -> TimeInterval { max(fastest, repeats * Foundation.pow(hastens, Double(max(0, step - 1)))) }
}

/// Turns what the hardware says, whenever it says it, into what a hand did. A value: the same readings and
/// ticks always come to the same events, so everything a pad can do is tested without one.
public struct PadReader: Sendable {
    public var feel: PadFeel
    public private(set) var snapshot = PadSnapshot.still

    private struct Press: Sendable {
        let since: TimeInterval
        var isHeld = false
        var step = 0
        var next: TimeInterval
    }

    private struct Going: Sendable {
        let way: PadDirection
        let isStick: Bool
        var step: Int
        var next: TimeInterval
    }

    private var presses: [PadButton: Press] = [:]
    private var going: Going?
    private var stickWay: PadDirection?
    private var overlooked: PadButtons = []
    private var overlooksStick = false

    public init(feel: PadFeel = PadFeel()) { self.feel = feel }

    /// Whether time alone can still bring something: a hold that is due, or the next move of a stick that is
    /// kept pushed. While it can, `tick` has to be called.
    public var wantsTicks: Bool { !presses.isEmpty || going != nil }

    /// Takes a reading in and tells what it comes to, in the order it happened.
    public mutating func read(_ reading: PadReading) -> [PadEvent] {
        var events = tick(at: reading.time)
        var down = reading.down
        down.set(.l2, pulled(.l2, reading.l2))
        down.set(.r2, pulled(.r2, reading.r2))
        overlooked.formIntersection(down)
        down.subtract(overlooked)
        let before = snapshot
        snapshot = PadSnapshot(
            time: reading.time, down: down, l2: travel(reading.l2), r2: travel(reading.r2),
            left: reading.left.shaped(rest: feel.rest, reach: feel.reach, power: feel.power),
            right: reading.right.shaped(rest: feel.rest, reach: feel.reach, power: feel.power))
        if before.right.isResting, !snapshot.right.isResting { events.append(event(.pushed, at: reading.time, stick: .right)) }
        for button in PadButton.allCases where before.down.has(button) != down.has(button) {
            events += down.has(button) ? press(button, at: reading.time) : release(button, at: reading.time, isCut: false)
        }
        if reading.left.length < feel.loose { overlooksStick = false }
        if !overlooksStick { events += steer(reading.left, at: reading.time) }
        return events
    }

    /// What is down in this reading was pressed for something else: before the app had the front, or under
    /// other letters. It counts once it has been up.
    public mutating func overlook(_ reading: PadReading) {
        overlooked = reading.down
        overlooked.set(.l2, reading.l2 >= feel.triggerUp)
        overlooked.set(.r2, reading.r2 >= feel.triggerUp)
        overlooksStick = reading.left.length >= feel.loose
    }

    /// Lets time pass with nothing new from the hardware.
    public mutating func tick(at time: TimeInterval) -> [PadEvent] {
        var events: [PadEvent] = []
        for button in PadButton.allCases {
            guard var press = presses[button] else { continue }
            if !press.isHeld, time - press.since >= feel.hold {
                press.isHeld = true
                events.append(event(.held(button), at: press.since + feel.hold))
            }
            while button.direction == nil, time >= press.next {
                press.step += 1
                events.append(event(.repeated(button, step: press.step), at: press.next))
                press.next += feel.pace(of: press.step)
            }
            presses[button] = press
        }
        while var current = going, time >= current.next {
            current.step += 1
            events.append(event(.moved(current.way, step: current.step), at: current.next, stick: current.isStick ? .left : nil))
            current.next += feel.pace(of: current.step)
            going = current
        }
        return events.sorted { $0.time < $1.time }
    }

    /// Lets go of everything the pad was doing, for a pad that went away or an app that lost the front. Every
    /// release is told, and none of them is the hand's.
    public mutating func letGo(at time: TimeInterval) -> [PadEvent] {
        let down = snapshot.down
        snapshot = PadSnapshot(time: time)
        going = nil
        stickWay = nil
        return down.buttons.flatMap { release($0, at: time, isCut: true) }
    }

    private func event(_ kind: PadEvent.Kind, at time: TimeInterval, stick: PadSide? = nil, isCut: Bool = false) -> PadEvent {
        PadEvent(kind, time: time, down: snapshot.down, stick: stick, isCut: isCut)
    }

    private func pulled(_ trigger: PadButton, _ travel: Double) -> Bool {
        travel >= (snapshot.down.has(trigger) ? feel.triggerUp : feel.triggerDown)
    }

    private func travel(_ value: Double) -> Double { value < 0.04 ? 0 : min(1, value) }

    private mutating func press(_ button: PadButton, at time: TimeInterval) -> [PadEvent] {
        presses[button] = Press(since: time, next: time + feel.firstRepeat)
        guard let way = button.direction else { return [event(.pressed(button), at: time)] }
        going = Going(way: way, isStick: false, step: 0, next: time + feel.firstRepeat)
        return [event(.pressed(button), at: time), event(.moved(way, step: 0), at: time)]
    }

    private mutating func release(_ button: PadButton, at time: TimeInterval, isCut: Bool) -> [PadEvent] {
        guard let press = presses.removeValue(forKey: button) else { return [] }
        if let way = button.direction, going?.way == way, going?.isStick == false { fallBack(at: time) }
        let isTap = !press.isHeld && !isCut
        return (isTap ? [event(.tapped(button), at: time)] : [])
            + [event(.released(button, after: time - press.since), at: time, isCut: isCut)]
    }

    /// A thumb that rolls over the cross leaves one arm while another is still down. That one goes on, and
    /// only once it has been held for as long as a move takes to go on by itself: it was not pressed anew.
    private mutating func fallBack(at time: TimeInterval) {
        let still = PadDirection.allCases.first { snapshot.down.has($0.button) }
        going = still.map { Going(way: $0, isStick: false, step: 0, next: time + feel.firstRepeat) }
    }

    /// Reads the left stick as a cross. The cross itself goes first where both say something.
    private mutating func steer(_ stick: PadStick, at time: TimeInterval) -> [PadEvent] {
        let way = way(of: stick)
        guard way != stickWay else { return [] }
        stickWay = way
        guard going?.isStick != false else { return [] }
        guard let way else {
            going = nil
            return []
        }
        going = Going(way: way, isStick: true, step: 0, next: time + feel.firstRepeat)
        return [event(.moved(way, step: 0), at: time, stick: .left)]
    }

    private func way(of stick: PadStick) -> PadDirection? {
        guard stick.length >= (stickWay == nil ? feel.catches : feel.loose) else { return nil }
        guard let now = stickWay, let next = stick.direction, next != now, next != now.opposite else { return stick.direction }
        let along = now.isVertical ? abs(stick.y) : abs(stick.x)
        let across = now.isVertical ? abs(stick.x) : abs(stick.y)
        let stillPoints = now.isVertical ? (stick.y > 0) == (now == .up) : (stick.x > 0) == (now == .right)
        return stillPoints && across < along * feel.turns ? now : next
    }
}
