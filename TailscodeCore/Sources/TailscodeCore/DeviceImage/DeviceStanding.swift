import Foundation

/// What keeps a device from ever painting by itself, or from doing it yet.
public enum DeviceLack: Sendable, Equatable {
    /// It was sold with less memory than the model is painted in.
    case memory
    /// The model is made for newer chips.
    case chip
    /// The device could, with a newer system on it, called by its name.
    case system(String)

    public var sentence: String {
        switch self {
        case .memory: return Localized.text("Needs %@ GB memory", "\(DeviceImageGen.memoryFloor)")
        case .chip: return Localized.text("Needs A19 Pro, M5 or newer")
        case .system(let name): return Localized.text("Needs %@", name)
        }
    }

    /// The first thing in the way, or nil where the device can paint. What can be done something about is said
    /// last, so nobody updates a device that would still be refused.
    ///
    /// - Parameters:
    ///   - isChipKnown: whether the model is compiled for its chip.
    ///   - system: what the system has to be, where it is older than that.
    public static func first(
        memory: UInt64 = ProcessInfo.processInfo.physicalMemory, isChipKnown: Bool, system: String?
    ) -> DeviceLack? {
        guard DeviceImageGen.hasMemory(memory) else { return .memory }
        guard isChipKnown else { return .chip }
        return system.map(DeviceLack.system)
    }
}

/// Where the device stands as one of those who paint. A client that has no painter for its device has none of these,
/// and lists no device.
public enum DeviceStanding: Sendable, Equatable {
    case ready
    /// It could paint, and the model is not on it.
    case absent
    /// The model is on its way, from 0 to 1.
    case arriving(Double)
    /// It was on its way, and something stopped it.
    case stopped
    case unable(DeviceLack)

    /// The same without how far it is, for whoever draws only what kind of a thing it is.
    public var stage: DeviceStanding {
        if case .arriving = self { return .arriving(0) }
        return self
    }

    /// Whether there is a setup to open: to begin, to follow or to go on with.
    public var canBeSetUp: Bool {
        switch self {
        case .absent, .arriving, .stopped: return true
        case .ready, .unable: return false
        }
    }
}
