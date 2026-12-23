import Foundation

/// Every controller there is, as one pad in one hand.
///
/// A client's source hands it what the hardware says, from whatever thread the hardware is read on. Anybody
/// reads it back the way that suits them: a scene that draws a frame asks for `latest` and for the events
/// since the last frame it drew, an interface listens, and both ask whether the pad is what the person has in
/// hand. None of it waits for the main thread.
public final class PadHub: @unchecked Sendable {
    public static let shared = PadHub()

    /// What listening gives back. Letting go of it ends the listening.
    public final class Listening: Sendable {
        private let end: @Sendable () -> Void
        init(_ end: @escaping @Sendable () -> Void) { self.end = end }
        deinit { end() }
    }

    /// What a scene has taken of the pad. Letting go of it gives everything back.
    public final class Claim: Sendable {
        private let end: @Sendable () -> Void
        init(_ end: @escaping @Sendable () -> Void) { self.end = end }
        deinit { end() }
    }

    /// Buttons and sticks that are somebody's.
    public struct Taken: Equatable, Sendable {
        public var buttons: PadButtons
        public var sticks: Set<PadSide>

        /// Whether the buttons the ring presses and goes back with are taken, so that there is no use for one.
        public var isWhole: Bool { buttons.has(.a) && buttons.has(.b) }

        public init(buttons: PadButtons = [], sticks: Set<PadSide> = []) {
            self.buttons = buttons
            self.sticks = sticks
        }
    }

    private struct Told {
        let mark: UInt64
        let event: PadEvent
        let isTaken: Bool
    }

    private struct Known {
        var identity: PadIdentity
        var last: PadReading?
    }

    private let lock = NSLock()
    private var pads: [String: Known] = [:]
    private var order: [String] = []
    private var held: String?
    private var reader = PadReader()
    private var setting = PadSetting.standard
    private var isAway = false
    private var isWantedAway = false
    private var isHeldInHand = false
    private var past: [Told] = []
    private var claims: [Int: Taken] = [:]
    private var nextClaim = 0
    private var pressedForScene: PadButtons = []
    private var mark: UInt64 = 0
    private var ears: [Int: @Sendable (PadEvent) -> Void] = [:]
    private var nextEar = 0
    private var player: (@Sendable (PadRumble, Double) -> Void)?

    /// How many events are kept for a reader that asks for them itself.
    private static let keeps = 256

    public init() {}

    /// Where everything on the pad in hand is now, with a pad at rest standing in for none.
    public var latest: PadSnapshot { lock.withLock { reader.snapshot } }

    /// The pad in hand: the one something was last pressed on, or the one that came last.
    public var pad: PadIdentity? { lock.withLock { held.flatMap { pads[$0]?.identity } } }

    /// Every pad that is connected, the first to come first.
    public var connected: [PadIdentity] { lock.withLock { order.compactMap { pads[$0]?.identity } } }

    /// Whether a pad was the last thing the person used, and not a finger, a key or a pointer. The ring and
    /// the hints stand for as long as it was.
    public var isInHand: Bool { lock.withLock { isHeldInHand } }

    /// How the sticks and letters are read, and whether pads are read at all.
    public var reads: PadSetting { lock.withLock { setting } }

    /// Whether time alone can still bring an event, and `tick` has to be called for it.
    public var wantsTicks: Bool { lock.withLock { reader.wantsTicks } }

    /// The events since `mark`, which is moved past them: what a scene asks each time it draws a frame. Start
    /// at `now` to hear only what comes after.
    public func events(since mark: inout UInt64) -> [PadEvent] {
        lock.withLock {
            let after = mark
            mark = self.mark
            return past.filter { $0.mark > after }.map(\.event)
        }
    }

    public var now: UInt64 { lock.withLock { mark } }

    /// The same without what a scene has taken: what the app's own interface goes by.
    public func untaken(since mark: inout UInt64) -> [PadEvent] {
        lock.withLock {
            let after = mark
            mark = self.mark
            return past.filter { $0.mark > after && !$0.isTaken }.map(\.event)
        }
    }

    /// Takes buttons and sticks for a scene that is on screen, for as long as it keeps what this gives back.
    /// The scene reads them off `latest` and `events(since:)` and the app's ring, hints and actions leave them
    /// alone; everything it does not take goes on meaning what it means everywhere. A button that is down as it
    /// is taken still ends where it began.
    public func claim(_ buttons: PadButtons, sticks: Set<PadSide> = []) -> Claim {
        let id = lock.withLock {
            nextClaim += 1
            claims[nextClaim] = Taken(buttons: buttons, sticks: sticks)
            return nextClaim
        }
        return Claim { [weak self] in self?.giveBack(id) }
    }

    public func claim(_ buttons: [PadButton], sticks: Set<PadSide> = []) -> Claim { claim(PadButtons(buttons), sticks: sticks) }

    /// Everything scenes have taken between them.
    public var taken: Taken { lock.withLock { takenNow } }

    /// Tells `hear` everything as it happens, on the thread the pad is read on. Letting go of everything can
    /// come from another one, so an interface that takes this to its own thread asks for `events(since:)` there,
    /// which are always in order.
    public func listen(_ hear: @escaping @Sendable (PadEvent) -> Void) -> Listening {
        let ear = lock.withLock {
            nextEar += 1
            ears[nextEar] = hear
            return nextEar
        }
        return Listening { [weak self] in self?.stopListening(ear) }
    }

    /// Has the pad in hand rumble, when it can and the person wants it to. `strength` is from 0 to 1.
    public func rumble(_ pattern: PadRumble, strength: Double = 1) {
        let play = lock.withLock { () -> (@Sendable (PadRumble, Double) -> Void)? in
            guard setting.isOn, setting.rumbles, isHeldInHand, isHearing else { return nil }
            return player
        }
        play?(pattern, strength)
    }

    /// Something else was used: a finger touched the glass, a key was pressed, the pointer moved. Until a
    /// button is pressed again nothing about the pad shows.
    public func putDown() { lock.withLock { isHeldInHand = false } }

    /// Takes over how pads are read. Everything held is let go of, because the letters may have changed under
    /// a thumb.
    public func adopt(_ setting: PadSetting) {
        tell {
            guard self.setting != setting else { return [] }
            self.setting = setting
            let events = reader.letGo(at: PadClock.now)
            reader.feel = PadFeel(reach: setting.reach)
            overlook()
            if !setting.isOn { isHeldInHand = false }
            return events
        }
    }

    /// The app has lost the front, or has it again. While it is away nothing a pad does is heard.
    public func setAway(_ away: Bool, at time: TimeInterval = PadClock.now) {
        tell { hearing(at: time) { isAway = away } }
    }

    /// Whether a pad is heard while the app is not in front, which nothing gets that does not ask for it: a
    /// game that goes on in a window beside the one that is being worked in.
    public var hearsAway: Bool {
        get { lock.withLock { isWantedAway } }
        set { tell { hearing(at: PadClock.now) { isWantedAway = newValue } } }
    }

    private var isHearing: Bool { !isAway || isWantedAway }
    /// Whether what a pad does is heard at all, so a source can rest while it is not.
    public var isHeard: Bool { lock.withLock { isHearing } }

    private func hearing(at time: TimeInterval, _ change: () -> Void) -> [PadEvent] {
        let before = isHearing
        change()
        guard isHearing != before else { return [] }
        guard isHearing else { return reader.letGo(at: time) }
        overlook()
        return []
    }

    private func overlook() {
        guard let held, let known = pads[held], let last = known.last else { return }
        reader.overlook(last.lettered(for: known.identity.kind, swaps: setting.swaps))
    }

    /// A source has found a pad, or knows more about one it had.
    public func arrive(_ pad: PadIdentity, at time: TimeInterval = PadClock.now) {
        tell {
            if pads[pad.id] == nil { order.append(pad.id) }
            pads[pad.id] = Known(identity: pad, last: pads[pad.id]?.last)
            var events: [PadEvent] = []
            if held == nil { held = pad.id }
            events.append(PadEvent(.arrived(pad), time: time, down: reader.snapshot.down))
            return events
        }
    }

    /// Something about a connected pad has changed, such as what is left in its battery.
    public func update(_ id: String, _ change: (inout PadIdentity) -> Void) {
        lock.withLock {
            guard var known = pads[id] else { return }
            change(&known.identity)
            pads[id] = known
        }
    }

    public func leave(_ id: String, at time: TimeInterval = PadClock.now) {
        tell {
            guard let gone = pads.removeValue(forKey: id) else { return [] }
            order.removeAll { $0 == id }
            var events: [PadEvent] = []
            if held == id {
                events = reader.letGo(at: time)
                held = order.last
                if held == nil { isHeldInHand = false }
            }
            events.append(PadEvent(.left(gone.identity), time: time, down: reader.snapshot.down))
            return events
        }
    }

    /// Takes in what a pad says. A pad at rest says nothing that counts, so one that lies on the table does not
    /// take the hand from the one that is being used.
    public func feed(_ reading: PadReading, from id: String) {
        tell {
            guard var known = pads[id], known.last.map({ !Self.isSame($0, reading) }) ?? true else { return [] }
            known.last = reading
            pads[id] = known
            guard setting.isOn, isHearing else { return [] }
            var events: [PadEvent] = []
            if held != id {
                guard Self.isUsed(reading) else { return [] }
                events = reader.letGo(at: reading.time)
                held = id
            }
            events += reader.read(reading.lettered(for: known.identity.kind, swaps: setting.swaps))
            if Self.isUsed(reading) { isHeldInHand = true }
            return events
        }
    }

    /// Lets time pass, for the holds and the moves that come by themselves.
    public func tick(at time: TimeInterval = PadClock.now) {
        tell { isHearing ? reader.tick(at: time) : [] }
    }

    /// Who makes the pad in hand rumble.
    public func plays(_ player: (@Sendable (PadRumble, Double) -> Void)?) { lock.withLock { self.player = player } }

    /// Changes something under the lock and tells the listeners what came of it once it is let go of, so that
    /// a listener may ask for whatever it likes.
    private func tell(_ change: () -> [PadEvent]) {
        lock.lock()
        let events = change()
        for event in events {
            mark += 1
            past.append(Told(mark: mark, event: event, isTaken: isTaken(event)))
        }
        if past.count > Self.keeps { past.removeFirst(past.count - Self.keeps) }
        let hearing = events.isEmpty ? [] : ears.sorted { $0.key < $1.key }.map(\.value)
        lock.unlock()
        for event in events { hearing.forEach { $0(event) } }
    }

    private var takenNow: Taken {
        claims.values.reduce(into: Taken()) { all, each in
            all.buttons.formUnion(each.buttons)
            all.sticks.formUnion(each.sticks)
        }
    }

    /// Whether this belongs to a scene, which a press decides for all that comes of it.
    private func isTaken(_ event: PadEvent) -> Bool {
        let taken = claims.isEmpty ? Taken() : takenNow
        if let stick = event.stick { return taken.sticks.contains(stick) }
        guard let button = event.button else { return false }
        if case .pressed = event.kind { pressedForScene.set(button, taken.buttons.has(button)) }
        return pressedForScene.has(button)
    }

    private func giveBack(_ claim: Int) { _ = lock.withLock { claims.removeValue(forKey: claim) } }

    private func stopListening(_ ear: Int) { _ = lock.withLock { ears.removeValue(forKey: ear) } }

    private static func isSame(_ one: PadReading, _ other: PadReading) -> Bool {
        one.down == other.down && one.l2 == other.l2 && one.r2 == other.r2 && one.left == other.left && one.right == other.right
    }

    private static func isUsed(_ reading: PadReading) -> Bool {
        !reading.down.isEmpty || reading.l2 > 0.3 || reading.r2 > 0.3 || reading.left.length > 0.35 || reading.right.length > 0.35
    }
}
