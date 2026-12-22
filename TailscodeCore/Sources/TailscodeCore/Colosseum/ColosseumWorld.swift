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
    }

    private struct Box {
        var posted: Posted?
        var hovered: String?
        var pressed: String?
        /// Since when an approval is being held.
        var held: Double?
        var lean = ColosseumPoint(x: 0, y: 0)
        /// When the person was last there, and since when they have asked for the dark.
        var stirred = -Double.infinity
        var rests: Double?
        var passage = ColosseumPassage.open
        var lost = false
        /// The same for whoever sets the words, who hears of it on a thread of its own.
        var sheetLost = false
    }

    private let lock = NSLock()
    private var box = Box()
    private let composer: ColosseumComposer
    private var painter = ColosseumPainter()

    public init(scribe: any ColosseumScribe) {
        composer = ColosseumComposer(scribe: scribe)
    }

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
        let page = composer.compose(
            ColosseumBrief(
                screen: reading.screen, style: reading.style, wall: reading.wall, hour: reading.hour, look: look, palette: palette, now: reading.now,
                answers: reading.answers),
            at: time)
        locked { box in
            var posted = Posted(page: page, palette: palette, source: reading.theme.dark, style: reading.style, time: time)
            if let waiting = box.posted, waiting.page.sheetTurn == page.sheetTurn {
                posted.page.patches = waiting.page.patches + page.patches
            }
            box.posted = posted
        }
        return page.controls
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

    /// Draws the moment `time` and hands it over. The frame is only good inside `render`. Answers how
    /// soon another is worth drawing; nil while there is nothing to draw yet.
    @discardableResult
    public func draw(at time: Double, _ render: (ColosseumFrame) -> Void) -> ColosseumPace? {
        let taken = locked { box -> Box in
            defer {
                box.posted = nil
                box.lost = false
            }
            return box
        }
        if taken.lost { painter.lose() }
        painter.scene.hovered = taken.hovered
        painter.scene.pressed = taken.pressed
        painter.scene.held = taken.held.map { ColosseumMath.unit((time - $0) / Self.holds) }
        painter.dims(stirred: taken.stirred, rests: taken.rests, at: time)
        painter.leans(to: taken.lean, at: time)
        painter.passage = taken.passage
        if let posted = taken.posted {
            painter.take(posted.page, palette: posted.palette, source: posted.source, style: posted.style, at: time)
        }
        guard painter.paint(at: time) else { return nil }
        render(painter.frame)
        return painter.pace(at: time)
    }
}
