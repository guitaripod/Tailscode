import Foundation

/// How fast a download is going, from what has come in the last few seconds.
public struct DownloadMeter: Sendable, Equatable {
    static let window: TimeInterval = 10
    /// How long nothing may come before the download is said to wait.
    public static let quietAfter: TimeInterval = 8
    /// Not looked at for this long, the app was asleep: what came meanwhile nobody saw, and its sleep is
    /// no silence.
    static let napAfter: TimeInterval = 4

    private var samples: [Sample] = []
    private var moved: Date
    private var looked: Date

    private struct Sample: Sendable, Equatable {
        let at: Date
        let received: Int
    }

    public init(now: Date = Date()) {
        moved = now
        looked = now
    }

    public private(set) var received = 0

    /// A count that went back, because a piece was started over, begins the measuring again.
    public mutating func note(_ received: Int, now: Date = Date()) {
        if let last = samples.last, received < last.received { samples = [] }
        if received > self.received || samples.isEmpty || hasSlept(now) { moved = now }
        looked = now
        self.received = received
        samples.append(Sample(at: now, received: received))
        while samples.count > 2, now.timeIntervalSince(samples[1].at) >= Self.window { samples.removeFirst() }
    }

    /// Bytes a second, or nil until there is enough to tell.
    public func rate(now: Date = Date()) -> Double? {
        guard let first = samples.first, let last = samples.last, !isQuiet(now: now) else { return nil }
        let span = last.at.timeIntervalSince(first.at)
        guard span >= 1, last.received > first.received else { return nil }
        return Double(last.received - first.received) / span
    }

    public func isQuiet(now: Date = Date()) -> Bool { hasStood(for: Self.quietAfter, now: now) }

    /// Whether nothing has come for that long.
    public func hasStood(for interval: TimeInterval, now: Date = Date()) -> Bool {
        !hasSlept(now) && now.timeIntervalSince(moved) >= interval
    }

    private func hasSlept(_ now: Date) -> Bool { now.timeIntervalSince(looked) >= Self.napAfter }

    /// How long the rest takes at this speed, or nil until that can be told.
    public func left(of total: Int, now: Date = Date()) -> TimeInterval? {
        rate(now: now).map { Double(max(0, total - received)) / $0 }
    }
}

/// Whether there is room for a file before any of it is fetched.
public enum DownloadRoom {
    /// What a device needs for itself besides.
    static let margin = 300 << 20

    public enum Verdict: Sendable, Equatable {
        case fits
        /// How many bytes would have to be freed first.
        case short(by: Int)
    }

    /// - Parameter held: what of the file is on the disk already.
    ///
    /// A piece is on the disk twice while it is written into the file, so there has to be room for
    /// one more than the rest of the file.
    public static func verdict(total: Int, held: Int, free: Int) -> Verdict {
        let rest = max(0, total - held)
        let needed = rest + min(rest, DownloadPieces.size(for: total)) + margin
        return needed <= free ? .fits : .short(by: needed - free)
    }

    /// How large a file has to be before it is asked about on a network that is paid for by the byte.
    public static let largeOnCellular = 100 << 20
}
