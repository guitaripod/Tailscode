import CodingAgentKit
import Foundation

/// How often the world is worth drawing now.
public enum ColosseumPace: Int, Sendable, Comparable {
    /// Nothing moves: once when something changes.
    case still
    /// A long quiet: a frame a second.
    case drowsy
    /// Grass and fire, and nobody at work.
    case calm
    /// Agents at work with nothing flying: one that holds its power, thinks or waits moves so slowly
    /// that no eye tells sixty frames a second from more.
    case steady
    /// Something fast: a leap, a blow, what either throws, words on their way, or the world being
    /// entered or left. As often as the screen can.
    case full

    /// The most frames a second worth drawing at this pace where a fight gets `most`; `calm` is how many
    /// grass and fire get.
    public func rate(most: Int, calm: Int) -> Int {
        switch self {
        case .full: return most
        case .steady: return min(most, 60)
        case .calm, .drowsy, .still: return min(most, calm)
        }
    }

    public static func < (a: ColosseumPace, b: ColosseumPace) -> Bool { a.rawValue < b.rawValue }

    /// The same for a small window that somebody only glances into: what holds still but for its breath is as large as
    /// a fingertip there, and a quarter of the frames say the same.
    public func rate(glimpsedAt most: Int) -> Int {
        switch self {
        case .full: return most
        case .steady: return min(most, 15)
        case .calm, .drowsy, .still: return min(most, 10)
        }
    }

    /// The frames a second a fight is drawn at on a display of `refreshHz`: every refresh up to 165 Hz,
    /// so it moves at the display's own pace, and every second one above that, so a 240 Hz panel runs it
    /// at 120 rather than at a rate no frame needs.
    public static func fullRate(refreshHz: Double) -> Int {
        guard refreshHz.isFinite, refreshHz > 0 else { return 60 }
        let every = refreshHz > 165 ? max(2, Int((refreshHz / 165).rounded(.up))) : 1
        return Int((refreshHz / Double(every)).rounded())
    }

    /// The most frames a second it is drawn at on a device as hot as `heat`. One held in a hand eases
    /// off as soon as it is warm, before it is so hot that the rest of the app has to slow down for it.
    public static func cap(_ most: Int, heat: ThermalState, savesPower: Bool, isHandheld: Bool) -> Int {
        let cooled: Int
        switch heat {
        case .nominal: cooled = most
        case .fair: cooled = isHandheld ? 60 : most
        case .serious: cooled = isHandheld ? 30 : 60
        case .critical: cooled = 30
        }
        return min(most, cooled, savesPower ? 60 : most)
    }
}

/// What a client hands over each time it has read the wall.
public struct ColosseumReading: Sendable {
    public var wall: AgentWall
    public var hour: AgentHour?
    public var theme: AppTheme
    public var screen: ColosseumScreen
    public var style: ColosseumStyle
    public var now: Date
    /// What came of the person's own answers, by the agent they were given to.
    public var answers: [String: ColosseumAnswer]

    public init(
        wall: AgentWall, hour: AgentHour?, theme: AppTheme, screen: ColosseumScreen, style: ColosseumStyle, now: Date,
        answers: [String: ColosseumAnswer] = [:]
    ) {
        self.wall = wall
        self.hour = hour
        self.theme = theme
        self.screen = screen
        self.style = style
        self.now = now
        self.answers = answers
    }
}

/// The Colosseum itself, behind one door for every client. Readings go in on one thread, where the
/// words are set; frames come out on another, where they are drawn; and what a person does to it
/// comes from a third. The three meet only in a small locked box, so none ever waits for another's
/// work. Times are seconds of one clock that never goes back, the client's to choose.
public final class ColosseumWorld: @unchecked Sendable {
    /// A page and what it was composed for.
    private struct Posted: Sendable {
        var page: ColosseumPage
        var palette: WallPalette
        var source: Palette
        var style: ColosseumStyle
        var time: Double
        var room: ColosseumRoom
    }

    private struct Box {
        var posted: Posted?
        /// The room that was read for last, and who is fought in the raid and who comes next.
        var room = ColosseumRoom.hunt
        /// The room that is seen, once one is, and all there is to press in the one that was read for.
        var shown: ColosseumRoom?
        var controls: [ColosseumControl] = []
        var bosses: [RaidBoss] = []
        var hovered: String?
        var pressed: String?
        /// Since when an approval is being held.
        var held: Double?
        var lean = ColosseumPoint(x: 0, y: 0)
        /// When the person was last there, and since when they have asked for the dark.
        var stirred = -Double.infinity
        var rests: Double?
        /// Whether the army has been called on since the last frame.
        var calls = false
        /// Whether the raid may have gone on somewhere else since the last frame.
        var rejoins = false
        /// Which way a controller pushes the view, and whether it was asked to go back to where it was.
        var push = ColosseumPoint(x: 0, y: 0)
        var resets = false
        var passage = ColosseumPassage.open
        /// What the window it comes out of or goes home into shows, until it is laid in its texture.
        var still: ColosseumStill?
        /// How round the corners of the view it is drawn in are, in points.
        var round = 0.0
        /// How much of its foot melts away, in points.
        var melt = 0.0
        var lost = false
        /// The same for whoever sets the words, who hears of it on a thread of its own.
        var sheetLost = false

        /// On the way to another room only its corner can be pressed: the rest of it stands where the room
        /// that is still seen has something else.
        var reachable: [ColosseumControl] { shown == nil || shown == room ? controls : controls.filter(\.kind.isTool) }
    }

    private let lock = NSLock()
    private var box = Box()
    private let composer: ColosseumComposer
    private var painter: ColosseumPainter
    private var raid: RaidPainter
    private var hunt: HuntPainter
    /// The raid and the hunt that are being made ready while another room is still looked into.
    private var coming: RaidPainter?
    private var comingHunt: HuntPainter?
    private var door = ColosseumDoor()
    /// The first page of a room that is still on its way in.
    private var pending: Posted?
    private var hasDrawn = false
    private let ledger: RaidLedger
    private let wardrobe: RaidWardrobe
    private let shelf: HuntShelf
    /// Everybody who is sculpted, kept from one room to the other.
    private let troupe: ColosseumCast
    /// The beat of what is heard, for the raid to keep to; nil when nothing is. Set before anything is drawn.
    public var beat: RaidClock?
    /// The most pixels a raid's fight is drawn in, for a GPU that is behind the times. Set before anything is drawn.
    public var budget: Double?
    /// What the raid is to be heard by, in this world's time. Only for whoever draws.
    private(set) var heard: [RaidSoundCall] = []

    public convenience init(scribe: any ColosseumScribe) { self.init(scribe: scribe, ledger: RaidLedger(), isPatient: false) }

    /// `isPatient` is for pictures nobody waits for: everything that is read or painted over many frames is
    /// there at once.
    public init(scribe: any ColosseumScribe, ledger: RaidLedger, isPatient: Bool) {
        composer = ColosseumComposer(scribe: scribe)
        self.ledger = ledger
        wardrobe = RaidWardrobe(isPatient: isPatient)
        shelf = HuntShelf(isPatient: isPatient)
        troupe = ColosseumCast(isPatient: isPatient)
        painter = ColosseumPainter(troupe: troupe)
        raid = RaidPainter(wardrobe: wardrobe, troupe: troupe)
        hunt = HuntPainter(shelf: shelf, troupe: troupe)
        raid.scene.battle.resume(ledger.record)
        box.bosses = [raid.scene.battle.boss, raid.scene.battle.next]
    }

    /// Whether another room came into sight with the last frame, and with it what there is to press in it.
    /// Only for whoever draws.
    private(set) var hasTurned = false

    /// What there is to press on what is seen now.
    public var controls: [ColosseumControl] { locked { $0.reachable } }

    /// The room that is looked into, or on its way in: the one the last reading's style names.
    public var room: ColosseumRoom { locked { $0.room } }

    private func locked<Value>(_ body: (inout Box) -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return body(&box)
    }

    /// Composes a reading and leaves it for the next frame. Called on one thread, never the one that
    /// draws. Answers what there is to press on it.
    @discardableResult
    public func read(_ reading: ColosseumReading, at time: Double) -> [ColosseumControl] {
        let dark = reading.style.isNight(at: reading.now)
        let palette = dark ? WallPalette.current(theme: reading.theme).night() : WallPalette.current(theme: reading.theme)
        let look = ColosseumLook(palette: palette, style: reading.style, now: reading.now)
        if locked({ box in defer { box.sheetLost = false }; return box.sheetLost }) { composer.lose() }
        MarkAnatomy.ready()
        let brief = ColosseumBrief(
            screen: reading.screen, style: reading.style, wall: reading.wall, hour: reading.hour, look: look, palette: palette, now: reading.now,
            answers: reading.answers)
        let room = reading.style.room, bosses = locked { $0.bosses }
        let page: ColosseumPage
        switch room {
        case .hunt: page = composer.hunt(brief, at: time)
        case .raid: page = composer.raid(brief, bosses: bosses, at: time)
        case .board: page = composer.compose(brief, at: time)
        }
        return locked { box in
            var posted = Posted(page: page, palette: palette, source: reading.theme.dark, style: reading.style, time: time, room: room)
            if let waiting = box.posted, waiting.page.sheetTurn == page.sheetTurn {
                posted.page.patches = waiting.page.patches + page.patches
            }
            box.posted = posted
            box.room = room
            box.controls = page.controls
            return box.reachable
        }
    }

    /// The control under the pointer, by its id.
    public func hover(_ id: String?) { locked { $0.hovered = id } }

    /// How long an approval is held before it is given.
    public static let holds = 0.8

    /// The control being pressed, and since when an approval is being held on it.
    public func press(_ id: String?, held: Double? = nil) {
        locked {
            $0.pressed = id
            $0.held = held
        }
    }

    /// How far the view leans, `-1...1` each way.
    public func lean(_ x: Double, _ y: Double) { locked { $0.lean = ColosseumPoint(x: ColosseumMath.clamp(x, -1, 1), y: ColosseumMath.clamp(y, -1, 1)) } }

    /// The person touched something, which brings the light back.
    public func stir(at time: Double) {
        locked {
            $0.stirred = time
            $0.rests = nil
        }
    }

    /// Calls the army of the raid on, to strike together on the next beat. Nothing comes of it in any other room,
    /// while there is no fight, or too soon after the last time.
    public func rally() { locked { $0.calls = true } }

    /// Takes the raid up from where it stands on this device, for a world that was out of sight while another was looked
    /// into.
    public func rejoin() { locked { $0.rejoins = true } }

    /// Which way the view of the raid is being pushed, `-1...1` each way. It goes on for as long as it is, and stays
    /// where it was left.
    public func push(_ x: Double, _ y: Double) { locked { $0.push = ColosseumPoint(x: x, y: y) } }

    /// Puts the view of the raid back to where it is without anybody's doing.
    public func resetView() { locked { $0.resets = true } }

    /// Goes dark now, until the person stirs.
    public func rest(at time: Double) { locked { $0.rests = time } }

    /// Whether it was sent dark by hand.
    public var isResting: Bool { locked { $0.rests != nil } }

    /// Everything a GPU kept is gone and has to be painted again; a reading has to follow, for the words.
    public func lose() {
        locked {
            $0.lost = true
            $0.sheetLost = true
        }
    }

    /// Turns the way in or out; every change goes through here so it starts from where it is.
    public func passage<Value>(_ change: (inout ColosseumPassage) -> Value) -> Value { locked { change(&$0.passage) } }

    /// The small window the way leads out of or into shows `still`, which stands in the middle of the pane as long as
    /// that is near it.
    public func glance(_ still: ColosseumStill?) { locked { $0.still = still } }

    /// Cuts the corners of all it draws to `round` points, for a small window: a display that takes the picture as it is
    /// leaves out whatever the system would have cut off it.
    public func trim(to round: Double) { locked { $0.round = round } }

    /// Has the last `points` of its foot fade to nothing, for a small window without an edge there.
    public func melt(_ points: Double) { locked { $0.melt = points } }

    /// Draws the moment `time` and hands it over. The frame is only good inside `render`. Answers how
    /// soon another is worth drawing; nil while there is nothing to draw yet. `behind` is how much later it is
    /// by the clock of what is heard, and `trims` whether its corners are cut.
    @discardableResult
    public func draw(at time: Double, behind: Double = 0, trims: Bool = true, _ render: (ColosseumFrame) -> Void) -> ColosseumPace? {
        let taken = locked { box -> Box in
            defer {
                box.posted = nil
                box.calls = false
                box.rejoins = false
                box.resets = false
                box.still = nil
                box.lost = false
            }
            return box
        }
        let round = trims ? taken.round : 0, melt = trims ? taken.melt : 0
        heard.removeAll(keepingCapacity: true)
        if taken.lost {
            troupe.lose()
            painter.lose()
            raid.lose()
            hunt.lose()
            coming = nil
            comingHunt = nil
            still = nil
        }
        if let seen = taken.still { unlaid = seen }
        if let posted = taken.posted {
            if let waiting = pending, waiting.page.sheetTurn == posted.page.sheetTurn {
                pending = posted
                pending?.page.patches = waiting.page.patches + posted.page.patches
            } else {
                pending = posted
            }
        }
        let left = door.shown, goes = pending?.room == taken.room || pending == nil
        let hasPage = pending?.room == taken.room
        awaitRoom(taken.room, hasPage: hasPage)
        hasTurned = door.go(
            to: taken.room, isReady: hasPage && isStocked(taken.room), isPainted: isPainted, dims: !isGlimpse, isSeen: hasDrawn, at: time)
        if taken.rejoins, isBehind, isStrip, raid.scene.battle.isFighting, raid.scene.battle.boss == ledger.record.boss { raid.scene.battle.resume(ledger.record) }
        if hasTurned || (taken.rejoins && isBehind) { enter(from: hasTurned && hasDrawn ? left : nil) }
        if hasTurned || !hasDrawn { locked { $0.shown = door.shown } }
        let posted = pending?.room == door.shown ? pending : nil
        if posted != nil { pending = nil }
        let pace: ColosseumPace?
        switch door.shown {
        case .hunt: pace = drawHunt(posted, taken, at: time, round: round, melt: melt, render)
        case .raid: pace = drawRaid(posted, taken, at: time, behind: behind, round: round, melt: melt, render)
        case .board: pace = drawBoard(posted, taken, at: time, round: round, melt: melt, render)
        }
        guard let pace else { return nil }
        hasDrawn = true
        return door.moves || !goes || taken.room != door.shown ? .full : pace
    }

    /// How dark it is between two rooms. Only for whoever draws.
    var dark: Double { door.dark }

    /// Who is fought in the raid and who comes next while it is looked into. Only for whoever draws.
    var cast: [RaidBoss] { door.shown == .raid ? [raid.scene.battle.boss, raid.scene.battle.next] : [] }

    /// Whether it can take the place of whatever stood there: a small window once everything in it has been painted and
    /// is clear of the mist, and again after it went to another room; a whole one at once. Only for whoever draws.
    func isPresentable(at time: Double) -> Bool {
        !isGlimpse || (!door.moves && mist(at: time) == 0)
    }

    private func mist(at time: Double) -> Double {
        switch door.shown {
        case .hunt: return hunt.mist(at: time)
        case .raid: return raid.mist(at: time)
        case .board: return painter.mist(at: time)
        }
    }

    private var isGlimpse: Bool {
        switch door.shown {
        case .hunt: return hunt.scene.hand.board.screen.isGlimpse
        case .raid: return raid.scene.board.screen.isGlimpse
        case .board: return painter.scene.screen.isGlimpse
        }
    }

    /// Whether everything in the room that is shown has been painted. Only for whoever draws.
    var isPainted: Bool {
        switch door.shown {
        case .hunt: return hunt.isPainted
        case .raid: return raid.isPainted
        case .board: return painter.isPainted
        }
    }

    /// Whether everybody who is to be seen in it is there as they are to be drawn. Only for whoever draws.
    var isStaffed: Bool { painter.troupe.isReady }

    /// Begins to make the raid or the hunt ready once there is a page of it, with another room still looked into, and lets
    /// go of what there is of it when the person would rather be somewhere else.
    private func awaitRoom(_ room: ColosseumRoom, hasPage: Bool) {
        guard hasDrawn else { return }
        if room == .raid, door.shown != .raid, hasPage, coming == nil {
            coming = RaidPainter(wardrobe: wardrobe, troupe: troupe)
            coming?.scene.battle.resume(ledger.record)
        } else if room != .raid, coming != nil {
            coming = nil
            wardrobe.clear()
            leaves += ColosseumRoom.raid.own
        }
        if room == .hunt, door.shown != .hunt, hasPage, comingHunt == nil {
            comingHunt = HuntPainter(shelf: shelf, troupe: troupe)
        } else if room != .hunt, comingHunt != nil {
            comingHunt = nil
            shelf.clear()
            leaves += ColosseumRoom.hunt.own
        }
    }

    /// Whether all that only this room is drawn from is there, for one that is not looked into yet.
    private func isStocked(_ room: ColosseumRoom) -> Bool {
        switch room {
        case .hunt: return comingHunt?.isStocked == true
        case .raid: return coming?.isStocked == true
        case .board: return true
        }
    }

    /// Has the next of what the room on its way in is drawn from sent over with `frame`.
    private func ready(within frame: inout ColosseumFrame) {
        guard let page = pending?.page else { return }
        if var next = coming {
            coming = nil
            next.budget = budget
            next.prepare(for: page.layout.screen, within: &frame)
            coming = next
        }
        if var next = comingHunt {
            comingHunt = nil
            next.prepare(for: page.layout, within: &frame)
            comingHunt = next
        }
    }

    /// Whether the raid that is shown is not where this device's own stands by now.
    private var isBehind: Bool {
        guard hasDrawn, door.shown == .raid else { return false }
        let battle = raid.scene.battle, record = ledger.record
        return record.boss != battle.boss || record.kills != battle.kills || abs(record.life - battle.life) > 0.03
    }

    /// Makes the room that is shown a new one, and lets go of what only the other was drawn from.
    private func enter(from left: ColosseumRoom?) {
        switch door.shown {
        case .raid:
            raid = coming ?? RaidPainter(wardrobe: wardrobe, troupe: troupe)
            coming = nil
            raid.isOutOfTheDark = left != nil
            raid.scene.battle.resume(ledger.record)
        case .hunt:
            hunt = comingHunt ?? HuntPainter(shelf: shelf, troupe: troupe)
            comingHunt = nil
            hunt.isOutOfTheDark = left != nil
        case .board: painter = ColosseumPainter(troupe: troupe)
        }
        if door.shown != .hunt { shelf.clear() }
        if door.shown != .raid {
            wardrobe.clear()
            heard.append(.score(nil, at: 0, entry: .now, fade: 0.5, skipIntro: false))
        }
        leaves = left == nil ? [] : (left?.own ?? [])
    }

    private var leaves: [ColosseumTexture] = []
    /// Whether the last frame was the world in its globe or its pane.
    private var isGlobed = false
    /// How large the picture is that the window it came out of left behind, while there is one.
    private var still: (width: Int, height: Int)?
    /// That picture until there is a frame to lay it in, which there is none of before the first page.
    private var unlaid: ColosseumStill?

    /// Takes the picture that waits for a frame that has room for it.
    private func laying(_ frame: ColosseumFrame) -> ColosseumStill? {
        guard !frame.isWhole, let next = unlaid else { return nil }
        unlaid = nil
        still = (next.width, next.height)
        return next
    }

    private var size: (width: Int, height: Int)? { unlaid.map { ($0.width, $0.height) } ?? still }
    private var isStrip: Bool { raid.scene.board.screen.isGlimpse }

    /// What nothing is drawn from any more: what only the room that was left was, and the picture of the world its
    /// globe showed, which is as large as the screen, once the world is all there is.
    private func spent(_ frame: ColosseumFrame) -> [ColosseumTexture] {
        defer {
            leaves = []
            isGlobed = !frame.isWhole
        }
        guard frame.isWhole, isGlobed else { return leaves }
        still = nil
        return leaves + [.world, .glance]
    }

    private func drawBoard(
        _ posted: Posted?, _ taken: Box, at time: Double, round: Double, melt: Double, _ render: (ColosseumFrame) -> Void
    ) -> ColosseumPace? {
        painter.scene.hovered = taken.hovered
        painter.scene.pressed = taken.pressed
        painter.scene.held = taken.held.map { ColosseumMath.unit((time - $0) / Self.holds) }
        painter.dims(stirred: taken.stirred, rests: taken.rests, at: time)
        painter.leans(to: taken.lean, at: time)
        painter.passage = taken.passage
        painter.isUnseen = door.dark >= 1
        painter.still = size
        if let posted { painter.take(posted.page, palette: posted.palette, source: posted.source, style: posted.style, at: time) }
        guard painter.paint(at: time) else { return nil }
        painter.finish(dark: door.dark, dropping: spent(painter.frame), laying: laying(painter.frame))
        painter.finish(round: round, melt: melt)
        painter.ready { ready(within: &$0) }
        render(painter.frame)
        return painter.pace(at: time)
    }

    private func drawHunt(
        _ posted: Posted?, _ taken: Box, at time: Double, round: Double, melt: Double, _ render: (ColosseumFrame) -> Void
    ) -> ColosseumPace? {
        hunt.scene.hand.board.hovered = taken.hovered
        hunt.scene.hand.board.pressed = taken.pressed
        hunt.scene.hand.board.held = taken.held.map { ColosseumMath.unit((time - $0) / Self.holds) }
        hunt.dims(stirred: taken.stirred, rests: taken.rests, at: time)
        hunt.leans(to: taken.lean, at: time)
        hunt.passage = taken.passage
        hunt.still = size
        if let posted { hunt.take(posted.page, palette: posted.palette, source: posted.source, style: posted.style, at: time) }
        guard hunt.paint(at: time) else { return nil }
        hunt.finish(dark: door.dark, dropping: spent(hunt.frame), laying: laying(hunt.frame))
        hunt.finish(round: round, melt: melt)
        hunt.ready { ready(within: &$0) }
        render(hunt.frame)
        return hunt.pace(at: time)
    }

    private func drawRaid(
        _ posted: Posted?, _ taken: Box, at time: Double, behind: Double, round: Double, melt: Double, _ render: (ColosseumFrame) -> Void
    ) -> ColosseumPace? {
        raid.scene.board.hovered = taken.hovered
        raid.scene.board.pressed = taken.pressed
        raid.scene.board.held = taken.held.map { ColosseumMath.unit((time - $0) / Self.holds) }
        raid.dims(stirred: taken.stirred, rests: taken.rests, at: time)
        raid.leans(to: taken.lean, at: time)
        raid.walks(taken.push, resets: taken.resets, at: time)
        raid.passage = taken.passage
        raid.still = size
        raid.budget = budget
        raid.isUnseen = door.dark >= 1
        let tempo: any RaidTempo = beat.map { RaidScoreTempo(clock: $0, ahead: behind) } ?? RaidMetronome()
        if let posted { raid.take(posted.page, palette: posted.palette, source: posted.source, style: posted.style, tempo: tempo, at: time) }
        if taken.calls { raid.scene.battle.rally(at: time, tempo: tempo) }
        guard raid.paint(at: time, tempo: tempo) else { return nil }
        heard += raid.sounds
        raid.sounds.removeAll(keepingCapacity: true)
        let battle = raid.scene.battle, bosses = [battle.boss, battle.next]
        ledger.keep(battle, at: time)
        if bosses != taken.bosses { locked { $0.bosses = bosses } }
        raid.finish(dark: door.dark, dropping: spent(raid.frame), laying: laying(raid.frame))
        raid.finish(round: round, melt: melt)
        raid.ready { ready(within: &$0) }
        render(raid.frame)
        return raid.pace(at: time)
    }
}
