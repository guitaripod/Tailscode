import Foundation

/// What any picture or clip in the app can be taken to the Studio for.
///
/// A picture is changed or set moving; a clip goes on from where it ends, or gives up one of its frames,
/// which from there is a picture like any other. Each names the lane it lands on, so no client decides it.
public enum StudioErrand: String, Sendable, CaseIterable {
    case edit
    case animate
    /// A new clip that opens where this one ends.
    case proceed
    /// A frame of a clip, chosen by eye.
    case frame

    public static let picture: [StudioErrand] = [.edit, .animate]
    public static let clip: [StudioErrand] = [.proceed, .frame]

    /// What a file of this type can be taken there for, and nothing for one that is neither.
    public static func offered(mime: String) -> [StudioErrand] {
        let mime = mime.lowercased()
        if mime.hasPrefix("image/"), !mime.hasPrefix("image/svg") { return picture }
        return mime.hasPrefix("video/") ? clip : []
    }

    public var title: String {
        switch self {
        case .edit: return Localized.text("Edit in Studio")
        case .animate: return Localized.text("Animate in Studio")
        case .proceed: return Localized.text("Continue in Studio")
        case .frame: return Localized.text("Use a Frame in Studio…")
        }
    }

    /// The same said about the one frame a player is holding still.
    public var frameTitle: String {
        self == .animate ? Localized.text("Animate this frame") : Localized.text("Edit this frame")
    }

    public var hint: String {
        switch self {
        case .edit: return Localized.text("Start a new picture from this one")
        case .animate: return Localized.text("Make a clip that opens on this picture")
        case .proceed: return Localized.text("Make a clip that starts where this one ends")
        case .frame: return Localized.text("Choose a moment, then edit or animate it")
        }
    }

    public var symbol: String {
        switch self {
        case .edit: return "paintbrush.pointed"
        case .animate: return "film"
        case .proceed: return "forward.end"
        case .frame: return "rectangle.dashed"
        }
    }

    public var glyph: String {
        switch self {
        case .edit: return "✎"
        case .animate: return "▶"
        case .proceed: return "»"
        case .frame: return "◫"
        }
    }

    /// Nil while a frame has still to be chosen, and with it what it is for.
    public var lane: StudioLaneKind? {
        switch self {
        case .edit: return .image
        case .animate, .proceed: return .video
        case .frame: return nil
        }
    }
}

/// A picture on its way to the Studio, as the file the Studio will hold.
public struct StudioParcel: Sendable, Equatable {
    public let path: String
    public let lane: StudioLaneKind

    public init(path: String, lane: StudioLaneKind) {
        self.path = path
        self.lane = lane
    }

    /// Gives a picture's bytes a file of the Studio's own, redrawn first where the machine could not open
    /// them (``ImageBytes/redraw``). Blocking, so never on the interface's thread. Nil when the bytes are
    /// no picture a render could start from.
    public static func pack(_ data: Data, named name: String, for lane: StudioLaneKind) -> StudioParcel? {
        let portable = ImageBytes.portable(data, named: name)
        guard let ext = ImageBytes.portableExtension(portable.data) else { return nil }
        let stem = ((portable.name as NSString).lastPathComponent as NSString).deletingPathExtension
        return ImageGenFiles.stage(portable.data, named: (stem.isEmpty ? "picture" : stem) + "." + ext)
            .map { StudioParcel(path: $0, lane: lane) }
    }
}

/// What the Studio is told about, and says, while something is brought to it.
public enum StudioParcelWords {
    public static var fetching: String { Localized.text("Bringing it to the Studio…") }
    public static var unreadable: String { ImageGenWords.unreadable }
    public static var noFrame: String { Localized.text("That moment of the clip could not be read. Try another one.") }
    public static var chooseFrame: String { Localized.text("Choose a frame") }
    public static var frameHint: String { Localized.text("Slide to the moment you want.") }
    public static var earlier: String { Localized.text("One frame back") }
    public static var later: String { Localized.text("One frame on") }
}

/// The moments of a clip that hold a picture.
///
/// A clip's own length is where its last frame stops being shown, so asking for the picture at that
/// instant finds none: the last one is half a frame earlier. A hand on a scrubber lands between frames,
/// and stepping has to move by exactly one.
public struct ClipFrames: Sendable, Equatable {
    public let duration: Double
    public let rate: Double

    /// What a clip is read at when its file does not say.
    public static let usualRate = 24.0

    public init(duration: Double, rate: Double) {
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.rate = rate.isFinite && rate >= 1 && rate <= 240 ? rate : Self.usualRate
    }

    public var count: Int { max(1, Int((duration * rate).rounded())) }

    /// The middle of the last frame.
    public var last: Double { moment(count - 1) }

    public func index(at seconds: Double) -> Int {
        guard seconds.isFinite else { return 0 }
        return min(max(0, Int(seconds * rate + 1e-6)), count - 1)
    }

    /// The middle of a frame, which no rounding puts on its neighbour.
    public func moment(_ index: Int) -> Double {
        min((Double(min(max(0, index), count - 1)) + 0.5) / rate, max(0, duration - 0.001))
    }

    public func step(from seconds: Double, by frames: Int) -> Double {
        moment(index(at: seconds) + frames)
    }

    /// Where the frame on show at a moment begins, which is what a person reads: the first one stands at
    /// nothing.
    public func start(at seconds: Double) -> Double { Double(index(at: seconds)) / rate }

    public func mark(at seconds: Double) -> String { Self.label(start(at: seconds)) }

    /// Where a moment stands in a clip, to the hundredth: two neighbouring frames never read alike.
    public static func label(_ seconds: Double) -> String {
        let hundredths = Int((max(0, seconds.isFinite ? seconds : 0) * 100).rounded(.down))
        return String(
            format: "%d:%02d.%02d", hundredths / 6000, hundredths / 100 % 60, hundredths % 100)
    }

    /// What a frame taken from a clip is called: after its moment, or only after the clip when it is the
    /// one the clip ends on.
    public static func name(of clip: String, at seconds: Double?) -> String {
        let given = ((clip as NSString).lastPathComponent as NSString).deletingPathExtension
        let stem = given.isEmpty ? "clip" : given
        guard let seconds else { return stem + ".png" }
        let mark = label(seconds).replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        return "\(stem)-\(mark).png"
    }
}
