import Foundation

/// Where setting up Tailscode's own model stands on a computer that can have it.
public enum OwnModelState: Sendable, Equatable {
    /// Not looked at yet.
    case unknown
    /// This computer cannot run it.
    case unfit(OwnModelHost.Unfit)
    /// It can be set up.
    case absent
    case fetching(OwnModelDownload)
    /// The person stopped the download; it goes on from here.
    case paused(OwnModelDownload)
    /// All of it is here and is being checked, opened and started.
    case preparing
    case ready(OwnModelReady)
    case failed(OwnModelFailure)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    /// The setup is under way and ends by itself.
    public var isWorking: Bool {
        switch self {
        case .fetching, .preparing: true
        default: false
        }
    }
}

/// How much of it has arrived.
public struct OwnModelDownload: Sendable, Equatable {
    public var done: Int64
    public var total: Int64
    public var perSecond: Double

    public var fraction: Double { total > 0 ? min(1, Double(done) / Double(total)) : 0 }

    public var secondsLeft: Double? {
        perSecond > 1 ? Double(max(0, total - done)) / perSecond : nil
    }
}

/// The model as it stands once it is set up.
public struct OwnModelReady: Sendable, Equatable {
    /// The graphics it runs on, nil where it runs on the processor.
    public var graphics: String?
    /// Whether the person's other devices may ask it, nil where this computer cannot offer that.
    public var lends: Bool?
    /// What it takes on the disk.
    public var bytes: Int64
}
