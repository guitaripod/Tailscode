import Foundation

/// The one door to everything the other machine makes.
///
/// Pictures and clips come off the same card, start from each other and are kept on the same machine, so
/// they are two lanes of one Studio rather than two places. Every client reaches it by this name and this
/// symbol, and the control says how both lanes stand at once (``StudioDoorLight``).
public enum StudioEntryPoint {
    public static var title: String { Localized.text("Studio") }

    /// The Studio's own name, where it stands as a title. A name is not translated.
    public static let fullTitle = "Tailscode Studio"

    /// The title on a menu row, where the ellipsis is the convention for "this opens something".
    public static var menuTitle: String { Localized.text("Studio…") }

    public static let symbol = "play.rectangle.on.rectangle"

    /// What a client without SF Symbols asks its icon theme for.
    public static let iconName = "applications-graphics-symbolic"

    /// What the control promises, which is a different promise before a machine is known.
    public static func tooltip(configured: Bool) -> String {
        configured
            ? Localized.text("Make and change pictures and clips")
            : Localized.text("Set up the machine that makes pictures and clips")
    }
}

extension StudioLaneKind {
    /// The lanes that make something, in the order the lane switch shows them.
    public static let making: [StudioLaneKind] = [.image, .video]

    /// What the lane switch calls the lane.
    public var title: String {
        switch self {
        case .image: return ImageGenEntryPoint.title
        case .video: return ForgeEntryPoint.title
        case .device: return Localized.text("Device")
        }
    }

    public var symbol: String {
        switch self {
        case .image: return ImageGenEntryPoint.symbol
        case .video: return ForgeEntryPoint.symbol
        case .device: return "iphone"
        }
    }
}

/// How both lanes stand, as the one light the door wears and the lane a press on it opens.
///
/// An ending nobody has read comes before work, because the ring has only one thing to say and an ending
/// is the one that waits for a person; a failure comes before a result. What the ring leaves out, the
/// words still say.
public struct StudioDoorLight: Sendable, Equatable {
    public let light: ForgeLight
    /// The lane the light is about, or the one used last while there is nothing to say.
    public let lane: StudioLaneKind
    /// Both lanes in words, or nil when neither has anything to add to the door's own name.
    public let spoken: String?

    public init(light: ForgeLight, lane: StudioLaneKind, spoken: String?) {
        self.light = light
        self.lane = lane
        self.spoken = spoken
    }

    /// - Parameter out: how many pictures are still owed.
    public static func read(
        image: ForgeLight, out: Int, video: ForgeLight, last: StudioLaneKind
    ) -> StudioDoorLight {
        let words = [ImageGenEntryPoint.spoken(image, out: out), video.spoken].compactMap { $0 }
        let spoken = words.isEmpty ? nil : words.joined(separator: ". ")
        let wantsVideo =
            image.pull == video.pull ? last == .video : video.pull > image.pull
        return StudioDoorLight(
            light: wantsVideo ? video : image, lane: wantsVideo ? .video : .image, spoken: spoken)
    }

    public func label() -> String { spoken ?? StudioEntryPoint.title }

    public func tooltip(configured: Bool) -> String {
        spoken ?? StudioEntryPoint.tooltip(configured: configured)
    }
}

extension ForgeLight {
    /// How much this light has to say next to another one's.
    fileprivate var pull: Int {
        switch self {
        case .dark: return 0
        case .waiting: return 1
        case .waking: return 2
        case .rendering, .saving: return 3
        case .landed: return 4
        case .failed: return 5
        }
    }
}

/// The lane the Studio was last on, so its door opens where somebody left it.
public enum StudioLaneMemory {
    nonisolated(unsafe) private static let defaults = UserDefaults.standard
    static let laneKey = "tailscode.studio.lane"

    /// The lane used last, else the one this device knows a machine for.
    public static func lane() -> StudioLaneKind {
        let kept = defaults.string(forKey: laneKey).flatMap(StudioLaneKind.init(rawValue:))
        if let kept, StudioLaneKind.making.contains(kept) { return kept }
        return ImageGenStore.filedEndpoint() == nil && ForgeStore.endpoint() != nil
            && !ForgeStore.history().isEmpty ? .video : .image
    }

    public static func remember(_ lane: StudioLaneKind) {
        guard StudioLaneKind.making.contains(lane), defaults.string(forKey: laneKey) != lane.rawValue
        else { return }
        defaults.set(lane.rawValue, forKey: laneKey)
    }
}
