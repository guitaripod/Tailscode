import Dispatch
import Foundation

/// Where the world is on its way in or out.
public enum ColosseumStanding: Sendable, Equatable {
    /// The globe is out, on its way in, on its way back or in somebody's hand.
    case underWay
    /// The world is all there is.
    case open
    /// Nothing of it is left to be seen.
    case gone
}

/// The clockwork every client shares: readings are set in type one after another on a queue of their
/// own, the way in waits for the first page, and what comes of it is reported. A client adds the
/// thread that draws, and what it draws with.
///
/// The world has a clock of its own, which falls behind the client's when a frame on the way in or out
/// takes long to make: the globe waits where it was rather than skip what nobody could see.
public final class ColosseumDesk: @unchecked Sendable {
    /// What it tells whoever holds it, each on the thread it says.
    public struct Reports: Sendable {
        /// There is something else to press; on the queue that sets words.
        public var controls: @Sendable ([ColosseumControl]) -> Void = { _ in }
        /// It has set out, is all there is or is gone; on the thread that draws.
        public var standing: @Sendable (ColosseumStanding) -> Void = { _ in }
        /// A pane on its way out is back over the window it came out of; on the thread that draws.
        public var landed: @Sendable () -> Void = {}
        /// Something changed that is worth a frame, however slow it had become; on any thread.
        public var wake: @Sendable () -> Void = {}

        public init() {}
    }

    private struct Box {
        /// The reading to be set next, and the one that was set last.
        var next: ColosseumReading?
        var latest: ColosseumReading?
        var isSetting = false
        var hasPage = false
        /// A way in that waits for the first page.
        var entry: Entry?
        /// Whether what a GPU kept may be missing.
        var isLost = false
        /// How far the world's clock is behind the client's.
        var behind = 0.0
        /// The controller, while somebody looks into the raid.
        var hands: RaidHands?
    }

    private struct Entry {
        var origin: ColosseumRect?
        var window: ColosseumPort?
        /// When a frame was first asked for with it there.
        var since: Double?
    }

    /// How long a way in out of a window waits for the world to be painted. It is slower than that only on a device
    /// that is far behind, where it sets out with the world still to come out of the mist.
    static let patience = 0.30

    /// The most the way in or out goes on from one frame to the next.
    static let longestStep = 0.05

    public let world: ColosseumWorld
    /// Set before anything is read or drawn.
    public var reports = Reports()
    /// What the raid is heard through; nil where nothing is.
    public private(set) var mixer: RaidMixer?
    /// What the score is still to do, in the world's time. Only for whoever draws.
    private var later: [RaidSoundCall] = []
    /// Whose own sounds the mixer was last told to have ready.
    private var cast: [RaidBoss] = []
    private let clock: @Sendable () -> Double
    private let words = DispatchQueue(label: "colosseum.words", qos: .userInitiated)
    private let lock = NSLock()
    private var box = Box()
    /// What was last told of the way in and out, and when a frame was last asked for.
    private var told: ColosseumStanding?
    private var hasLanded = false
    private var drawn: Double?

    /// `clock` counts the same seconds the frames are asked for in.
    public init(scribe: any ColosseumScribe, clock: @escaping @Sendable () -> Double) {
        world = ColosseumWorld(scribe: scribe)
        self.clock = clock
    }

    /// The same with the raid heard through `mixer`, and what came of it kept in `ledger`.
    public init(scribe: any ColosseumScribe, mixer: RaidMixer?, ledger: RaidLedger, clock: @escaping @Sendable () -> Double) {
        world = ColosseumWorld(scribe: scribe, ledger: ledger, isPatient: false)
        world.beat = mixer?.clock
        self.mixer = mixer
        self.clock = clock
    }

    private func locked<Value>(_ body: (inout Box) -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return body(&box)
    }

    /// The time in the world.
    public var now: Double { clock() - locked { $0.behind } }

    /// How far open it is now, `0...1`.
    public var openness: Double {
        let now = now
        return world.passage { $0.openness(at: now) }
    }

    /// Hands it a reading. One that is still waiting to be set gives way to it, so words never fall
    /// behind what is known.
    public func read(_ reading: ColosseumReading) {
        let begins = locked { box -> Bool in
            box.next = reading
            defer { box.isSetting = true }
            return !box.isSetting
        }
        guard begins else { return }
        words.async { [weak self] in self?.set() }
    }

    private func set() {
        while let reading = locked({ box -> ColosseumReading? in
            defer { box.next = nil }
            box.latest = box.next ?? box.latest
            box.isSetting = box.next != nil
            return box.next
        }) {
            let controls = world.read(reading, at: now)
            locked { $0.hasPage = true }
            reports.controls(controls)
            reports.wake()
        }
    }

    /// Has the world painted where nobody sees it, for a way in out of `window` that may be asked for any moment.
    public func ready(on origin: ColosseumRect, of window: ColosseumPort) {
        world.stir(at: now)
        world.passage {
            $0 = ColosseumPassage()
            $0.wait(on: origin, of: window)
        }
        reports.wake()
    }

    /// Lets the world in out of `origin` as soon as there is a page to show, so the way in is never
    /// spent on nothing; out of a `window`, which goes on showing its own picture, once the world is painted too, so
    /// no frame of the way in has to wait for one that is still to be made.
    public func enter(from origin: ColosseumRect?, of window: ColosseumPort? = nil, fades: Bool) {
        world.stir(at: now)
        world.passage {
            $0 = ColosseumPassage()
            $0.fades = fades
            if let origin, let window, !fades { $0.wait(on: origin, of: window) }
        }
        locked { $0.entry = Entry(origin: origin, window: window) }
        reports.wake()
    }

    /// Draws the world back into `origin`, or puts it out where it is.
    public func leave(to origin: ColosseumRect?, of window: ColosseumPort? = nil, fades: Bool) {
        turn { passage, now in
            passage.fades = fades
            if origin == nil { passage.forgetOrigin() }
            passage.leave(to: origin, of: window, at: now)
        }
    }

    /// Changes the way in or out where it stands now.
    public func turn(_ change: (inout ColosseumPassage, Double) -> Void) {
        let now = now
        locked { $0.entry = nil }
        world.passage { change(&$0, now) }
        reports.wake()
    }

    /// Does something to the world that is worth a frame.
    public func touch(_ change: (ColosseumWorld, Double) -> Void) {
        change(world, now)
        reports.wake()
    }

    /// Has the raid take what it needs of a controller, or give it back: its right stick walks round the fight and
    /// it is felt when something heavy lands. Nil gives it back.
    public func take(_ pad: PadHub?) {
        locked { $0.hands = pad.map(RaidHands.init) }
        if pad == nil { world.push(0, 0) }
    }

    /// Whatever draws lost a frame and perhaps what was painted in it: all of it is painted again.
    public func lose() { locked { $0.isLost = true } }

    /// Whether everything has to be made anew before the next frame, which is then on its way.
    public func recovers() -> Bool {
        let latest = locked { box -> ColosseumReading? in
            defer { box.isLost = false }
            return box.isLost ? box.next ?? box.latest : nil
        }
        guard let latest else { return false }
        world.lose()
        read(latest)
        return true
    }

    /// Draws the frame that is shown at `moment`, on the one thread that draws. Answers how soon another
    /// is worth it, which is at once for a way in that waits: a display that was let go of takes long to ask again. `isBusy` says that the GPU has not caught up with the frames before it, and a way in that waits for
    /// what they paint goes on waiting.
    public func draw(at moment: Double, isBusy: Bool = false, _ render: (ColosseumFrame) -> Void) -> ColosseumPace {
        let time = steady(moment)
        if let entry = due(at: moment, isBusy: isBusy) { world.passage { $0.enter(from: entry.origin, of: entry.window, at: time) } }
        if let push = locked({ $0.hands?.push }) { world.push(push.x, push.y) }
        let pace = world.draw(at: time, behind: moment - time, render)
        let felt = locked { box in box.hands?.feel(world.heard, at: time).map { ($0, box.hands?.hub) } }
        if let (beat, hub) = felt { hub?.rumble(beat.pattern, strength: beat.strength) }
        if world.hasTurned {
            words.async { [weak self] in if let self { reports.controls(world.controls) } }
        }
        say(at: time, behind: moment - time)
        tell(at: time)
        return pace ?? (world.passage { $0.isWaiting } ? .full : .still)
    }

    /// The way in whose time has come, which is then taken off the desk.
    private func due(at moment: Double, isBusy: Bool) -> Entry? {
        let isPainted = world.isPainted && world.isStaffed && !isBusy
        return locked { box in
            guard box.hasPage, let entry = box.entry else { return nil }
            let since = entry.since ?? moment
            box.entry?.since = since
            guard entry.window == nil || isPainted || moment - since >= Self.patience else { return nil }
            box.entry = nil
            return entry
        }
    }

    /// Hands the mixer what the raid is to be heard by: a blow at once, with the moment it falls on, and
    /// everything the score does only when it is due.
    private func say(at time: Double, behind: Double) {
        guard let mixer else { return }
        if world.cast != cast {
            cast = world.cast
            mixer.cast(cast.map(\.traits.family))
        }
        for call in world.heard {
            if case .play = call { call.moved(by: behind).say(to: mixer) } else { later.plan(call) }
        }
        guard !later.isEmpty else { return }
        for call in later where call.time <= time { call.say(to: mixer) }
        later.removeAll { $0.time <= time }
    }

    /// The world's time for a frame that is shown at `moment`.
    private func steady(_ moment: Double) -> Double {
        let behind = locked { $0.behind }, before = (drawn ?? moment) - behind
        drawn = moment
        let overdue = world.passage { $0.overdue(at: moment - behind, after: before, step: Self.longestStep) }
        if overdue > 0 { locked { $0.behind += overdue } }
        return moment - behind - overdue
    }

    /// Says when the world sets out, has come all the way in or is gone, once there is one to see. A small window's has
    /// come in when it is clear, and is on its way again while its other room is painted: until then something else stands in its place.
    private func tell(at time: Double) {
        guard !world.passage({ $0.isWaiting }) else { return }
        let landed = world.passage { $0.hasLanded(at: time) }
        if landed, !hasLanded { reports.landed() }
        hasLanded = landed
        let isClear = world.isPresentable(at: time)
        let standing = world.passage { passage -> ColosseumStanding in
            passage.isOpen(at: time) ? (isClear ? .open : .underWay) : (passage.isClosed(at: time) ? .gone : .underWay)
        }
        guard standing != told, locked({ $0.hasPage && $0.entry == nil }) else { return }
        guard told != nil || isClear || !world.passage({ $0.isOpen(at: time) }) else { return }
        told = standing
        reports.standing(standing)
    }
}
