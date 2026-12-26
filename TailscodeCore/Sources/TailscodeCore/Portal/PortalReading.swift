/// What a client knows about the opening its pictures come out of, handed over whenever any of it changes.
public struct PortalReading: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        /// Nothing is asked for: it breathes and waits for words.
        case calling
        /// The words are written: the opening takes the shape of what they would make.
        case framed
        /// Asked for, and nothing painted yet: the words fall in and the edge gathers strength.
        case summoning
        /// The picture is coming up out of it, a step at a time.
        case painting
        /// Painted, and on its way here.
        case ripening
        /// A finished picture holds the stage.
        case holding
        /// The render failed.
        case spent
        /// The render was stopped, or there is nothing to open for.
        case closed

        /// Whether a render is out.
        public var isWorking: Bool { self == .summoning || self == .painting || self == .ripening }
    }

    public var phase: Phase
    /// The render it is about, which gives it its character.
    public var seed: UInt64
    /// How far through its phase it is, 0...1.
    public var progress: Double
    /// The step the picture is at. Each one is a beat of the light.
    public var step: Int
    /// How many other renders are out or ahead of it.
    public var others: Int
    /// The rectangle the picture has or will have, in the view's points.
    public var frame: ColosseumRect
    /// How round that rectangle's corners are.
    public var corner: Double
    /// The room around it that nothing else covers, which an opening with no picture in it is a circle in.
    public var room: ColosseumRect
    /// Where the words come from.
    public var well: ColosseumPoint
    /// The whole view.
    public var width: Double
    public var height: Double
    /// Nothing may move: the state is shown and that is all.
    public var isStill: Bool

    public init(
        phase: Phase = .calling, seed: UInt64 = 0, progress: Double = 0, step: Int = 0, others: Int = 0,
        frame: ColosseumRect = .zero, corner: Double = 0, room: ColosseumRect = .zero,
        well: ColosseumPoint = ColosseumPoint(x: 0, y: 0), width: Double = 0, height: Double = 0,
        isStill: Bool = false
    ) {
        self.phase = phase
        self.seed = seed
        self.progress = progress
        self.step = step
        self.others = others
        self.frame = frame
        self.corner = corner
        self.room = room
        self.well = well
        self.width = width
        self.height = height
        self.isStill = isStill
    }
}
