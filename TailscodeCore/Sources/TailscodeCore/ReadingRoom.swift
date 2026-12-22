import Foundation

/// The room a short window gives a conversation while it is being read.
///
/// A phone held sideways keeps about half of its height for the bar and the box, which leaves a
/// few lines of the answer between them. So while a reader drags the page anywhere away from its
/// two ends, the bar slides up and the box, with its chips, slides down past the bottom edge. The
/// bar comes back on the first row, where the title and the way back are what a reader looks for,
/// but the box stays away there: the oldest words are being read, and a box over them only hides
/// them. Both come back at the end of the conversation, at the arrow that jumps to the end, and
/// the moment anything wants the box itself: the keyboard, a lift, a list over it, a find, a call.
///
/// Near the end the box rides in with the page rather than waiting for it: the room under the
/// last row is the box's own, so as the end scrolls into view the box is drawn exactly into the
/// space it left (`boxDrop`). A page let go in that stretch stays where the hand left it, with the
/// box as far in as the page brought it: the last lines are read there and what stands among them
/// is pressed there, so nothing carries the page the rest of the way.
///
/// Toolkit-free so every client reads one rule; a client feeds it the page as the scroll view
/// moves and applies the stance it answers.
public struct ReadingRoom: Sendable, Equatable {
    public enum Stance: Sendable, Equatable {
        case docked
        case aside
        /// On the first row: the bar is home and the box is still away.
        case atTop
    }

    /// Where the page stands, read from the scroll view on every pass.
    public struct Page: Sendable, Equatable {
        public var offset: Double
        /// How far the page is above the offset at which its end rests against the docked box.
        public var fromEnd: Double
        /// How far the page is below the offset at which its first row rests with the header
        /// away, so a header stepping aside never moves the top the page is measured from.
        public var fromTop: Double

        public init(offset: Double, fromEnd: Double, fromTop: Double) {
            self.offset = offset
            self.fromEnd = fromEnd
            self.fromTop = fromTop
        }
    }

    /// What may step aside in the window the conversation is in now.
    public struct Parts: Sendable, Equatable {
        public var header: Bool
        public var box: Bool

        public init(header: Bool, box: Bool) {
            self.header = header
            self.box = box
        }

        public static let none = Parts(header: false, box: false)

        public var any: Bool { header || box }
    }

    public private(set) var stance: Stance = .docked
    private var travel: Double = 0
    private var lastOffset: Double?
    /// A released page was brought home and is still gliding there: its glide is the reader
    /// arriving, not reading, until a finger takes the page again.
    private var homing = false

    public init() {}

    /// How far one reading drag must carry the page before anything moves, so a nudge, a tap that
    /// slipped or the bounce at an end never sends the chrome away.
    public static let leaveTravel: Double = 48

    /// How close to an end counts as being on it.
    public static let arrival: Double = 2

    /// How close to the end a released page must be coming to rest for the box to be put down on
    /// it: less than a line, so a box is never left a sliver short of its place and a reader is
    /// never carried past words they stopped at.
    public static let landing: Double = 12

    /// The height under which a window is short enough to be worth it: every iPhone either way
    /// up, the iPhone Duo's displays and an iPad window held sideways. A full iPad page upright,
    /// or the largest held sideways, has a dozen answers' worth of room already.
    public static let shortWindow: Double = 1000

    /// What may step aside, by what each part costs this window. A header of floating buttons with
    /// no title, the phone's, covers no more than its buttons and never needs to leave. A bar that
    /// runs down a side edge costs width, not height, and taking it away would reflow every line
    /// of the transcript; in
    /// the laptop pose the box lives on the base, under the hands, and takes its room from the
    /// half that lies flat rather than the half being read. A screen reader keeps everything
    /// where it was found.
    public static func parts(
        windowHeight: Double, barOnSide: Bool, headerFloats: Bool = false, laptopPose: Bool,
        enabled: Bool, screenReader: Bool
    ) -> Parts {
        guard enabled, !screenReader, windowHeight > 0, windowHeight < shortWindow else {
            return .none
        }
        return Parts(header: !barOnSide && !headerFloats, box: !laptopPose)
    }

    /// A reader has put a finger on the page: the distance is counted from here.
    public mutating func dragBegan(at page: Page) {
        travel = 0
        homing = false
        lastOffset = page.offset
    }

    /// The page moved. `byReader` is true while a finger drags it or its fling carries on, and
    /// false for every move the app makes itself (following the answer, a jump, a find), which
    /// can bring the chrome home at an end but never sends it away.
    public mutating func scrolled(to page: Page, byReader: Bool, depth: Double) -> Stance? {
        defer { lastOffset = page.offset }
        if page.fromEnd <= Self.arrival { return dock() }
        if stance == .aside {
            guard page.fromTop <= Self.arrival else { return nil }
            travel = 0
            stance = .atTop
            return .atTop
        }
        guard byReader, !homing else { return nil }
        if let lastOffset { travel += abs(page.offset - lastOffset) }
        guard travel >= Self.leaveTravel, page.fromEnd > max(depth, Self.arrival),
            page.fromTop > Self.arrival
        else { return nil }
        stance = .aside
        return .aside
    }

    /// The finger lifted. A page let go where it will come to rest on the end is a reader arriving,
    /// so everything docks now rather than after the glide; one let go onto the first row brings
    /// the bar home now and leaves the box away, unless the end is in view as well.
    public mutating func released(toward landing: Page, depth: Double) -> Stance? {
        guard stance != .docked else { return nil }
        let onTop = landing.fromTop <= Self.arrival
        if landing.fromEnd <= Self.landing || (onTop && landing.fromEnd < depth) {
            homing = true
            return dock()
        }
        guard stance == .aside, onTop else { return nil }
        homing = true
        travel = 0
        stance = .atTop
        return .atTop
    }

    /// Brings everything home, whatever the page is doing: a press on the arrow, the keyboard, a
    /// pose or a window that no longer allows it, the conversation leaving the screen.
    public mutating func dock() -> Stance? {
        travel = 0
        guard stance != .docked else { return nil }
        stance = .docked
        return .docked
    }

    /// How far below its place the box is drawn. Aside it is gone, except where the end of the
    /// page has scrolled into the room it left, which it fills exactly; docked it is home.
    public func boxDrop(at page: Page, depth: Double) -> Double {
        guard stance != .docked, depth > 0 else { return 0 }
        return min(depth, max(0, page.fromEnd))
    }
}

/// Whether the chrome steps aside while a conversation is read. One key on every client, on
/// unless turned off.
public enum ReadingRoomSetting {
    public static let defaultsKey = "tailscode.readingRoom"
    public static let didChange = Notification.Name("tailscode.readingRoom.didChange")

    public static var isEnabled: Bool {
        if UserDefaults.standard.object(forKey: defaultsKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: defaultsKey)
    }

    public static func setEnabled(_ value: Bool) {
        UserDefaults.standard.set(value, forKey: defaultsKey)
        StoreNotice.post(didChange)
    }

    public static var title: String { Localized.text("Make room while reading") }

    public static var explanation: String {
        Localized.text(
            "On a short screen the header and the message box step aside while you scroll a conversation. The header comes back at the top, and both come back at the end or when you tap the arrow.")
    }
}
