import Foundation

/// Several pictures asked for at once: one ask, a number of seeds, and each a job of its own on the
/// machine. A batch painted by the machine as one shares a single seed between its pictures, so any
/// one of them could never be asked for again; jobs of their own can.
public struct ImageGenBatch: Sendable, Equatable, Codable {
    public let id: String
    public let index: Int
    public let of: Int
    /// How many of its siblings have landed so far.
    public var landed: Int
    /// When the machine began on the first of them. Nil until one has landed.
    public var began: Date?

    public init(id: String, index: Int, of: Int, landed: Int = 0, began: Date? = nil) {
        self.id = id
        self.index = index
        self.of = of
        self.landed = landed
        self.began = began
    }
}

/// One picture asked for and not yet here.
///
/// It is written down before it is sent, under a name this device chose, so there is no moment at
/// which closing the app loses it: the machine files the job under that name, and writes the
/// picture under a file name made from it, which is enough to find the picture even on a machine
/// that restarted since and remembers no job at all.
public struct ImageGenJob: Sendable, Equatable, Codable, Identifiable {
    public enum Phase: Sendable, Equatable, Codable {
        /// Written down here and not yet taken by the machine.
        case sending
        /// Taken, behind this many others.
        case waiting(ahead: Int)
        case painting
        /// Painted; the file is on its way here.
        case collecting
        case failed(String)
    }

    /// The job as this device's surfaces know it, the same through every retry.
    public let id: String
    /// What the machine calls this attempt at it.
    public internal(set) var remoteID: String
    /// The name its socket is opened under. The machine keeps one socket for each and addresses a
    /// job's frames to whoever queued it, so every attempt has its own.
    public internal(set) var clientID: String
    public internal(set) var endpoint: ImageGenEndpoint
    public internal(set) var ask: ImageGenAsk
    public let seed: UInt64
    public internal(set) var askedAt: Date
    /// The start of the name the machine writes the picture under.
    public internal(set) var prefix: String
    /// What the machine calls each picture this works from, once all of them are there.
    public internal(set) var placed: [String]?
    /// Whether the job has been posted at all. A post that was never answered may still have been
    /// taken, so a second one is only made after asking.
    public internal(set) var attempted: Bool
    /// Whether the machine has said it took the job.
    public internal(set) var confirmed: Bool
    public internal(set) var phase: Phase
    /// When the machine was first seen painting it.
    public internal(set) var startedAt: Date?
    public internal(set) var batch: ImageGenBatch?
    /// The seconds a picture like it has been taking, when any has been measured.
    public internal(set) var expected: TimeInterval?
    /// Which surface asked. A surface that is gone leaves its jobs to the Studio.
    public internal(set) var owner: String
    public internal(set) var progress: ImageGenProgress?
    /// Since when the machine has not answered about it.
    public internal(set) var silentSince: Date?
    /// Why the cloud did not make it, on a job that failed there.
    public internal(set) var refusal: CloudRefusal?
    /// Not asked for before this, because somebody chose to wait until Cloud opens.
    public internal(set) var notBefore: Date?

    public init(
        id: String = ImageGenJob.mint(), endpoint: ImageGenEndpoint, ask: ImageGenAsk, seed: UInt64,
        askedAt: Date = Date(), batch: ImageGenBatch? = nil, expected: TimeInterval? = nil,
        owner: String = ImageGenQueue.mainOwner, phase: Phase = .sending
    ) {
        self.id = id
        self.remoteID = id
        self.clientID = "tailscode-" + id
        self.endpoint = endpoint
        self.ask = ask
        self.seed = seed
        self.askedAt = askedAt
        self.prefix = Self.prefix(askedAt: askedAt, id: id)
        self.placed = nil
        self.attempted = false
        self.confirmed = false
        self.phase = phase
        self.startedAt = nil
        self.batch = batch
        self.expected = expected
        self.owner = owner
        self.progress = nil
        self.silentSince = nil
        self.refusal = nil
        self.notBefore = nil
    }

    private enum CodingKeys: String, CodingKey {
        case id, remoteID, clientID, endpoint, ask, seed, askedAt, prefix, placed, attempted
        case confirmed, phase, startedAt, batch, expected, owner, refusal, notBefore
    }

    /// A job's name in the only form the machine takes one in: a lowercase UUID.
    public static func mint() -> String { UUID().uuidString.lowercased() }

    /// The day, the second and a piece of the job's own name: files made here sort by when they
    /// were asked for in the machine's folder, and no two attempts can ever share one.
    static func prefix(askedAt: Date, id: String) -> String {
        let parts = Calendar.utc.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: askedAt)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let time = String(
            format: "%02d%02d%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        return "tailscode_\(day)-\(time)-\(id.prefix(8))"
    }

    /// The file the machine will have written when it is done, known before it starts: the machine
    /// numbers the files under a name from one, and nothing else is ever written under this one.
    public var expectedItem: ImageGenLibraryItem {
        ImageGenLibraryItem(filename: prefix + "_00001_.png")
    }

    /// The same picture asked for afresh: a new name on the machine for the same job here.
    func again(at moment: Date = Date()) -> ImageGenJob {
        var fresh = self
        let name = Self.mint()
        fresh.remoteID = name
        fresh.clientID = "tailscode-" + name
        fresh.askedAt = moment
        fresh.prefix = Self.prefix(askedAt: moment, id: name)
        fresh.placed = nil
        fresh.attempted = false
        fresh.confirmed = false
        fresh.phase = .sending
        fresh.startedAt = nil
        fresh.progress = nil
        fresh.silentSince = nil
        fresh.refusal = nil
        fresh.notBefore = nil
        return fresh
    }

    public var recipe: ImageGenRecipe { ask.recipe(seed: seed, references: placed) }

    /// Whether the machine still owes this picture.
    public var isOut: Bool {
        if case .failed = phase { return false }
        return true
    }

    public var failure: String? {
        if case .failed(let reason) = phase { return reason }
        return nil
    }

    public var isPainting: Bool {
        switch phase {
        case .painting, .collecting: return true
        case .sending, .waiting, .failed: return false
        }
    }

    /// Whether a change is one to write down. How far along a job is comes from the machine every
    /// second and is never worth a write.
    func differsOnFile(from other: ImageGenJob) -> Bool {
        remoteID != other.remoteID || attempted != other.attempted || confirmed != other.confirmed
            || placed != other.placed || startedAt != other.startedAt || owner != other.owner
            || batch != other.batch || failure != other.failure || refusal != other.refusal
            || notBefore != other.notBefore || endpoint != other.endpoint || ask != other.ask
    }

    /// Whether it waits for a moment that has not come, with nothing being done about it until then.
    public func isPostponed(at now: Date = Date()) -> Bool { isOut && notBefore.map { $0 > now } ?? false }

    /// Whether taking it back still saves anything. The cloud finishes what it has begun and counts it, so
    /// from there on it lands.
    public var canStop: Bool { isOut && !(endpoint.isCloud && attempted) }
}

extension ImageGenJob {
    /// How long a machine is given to answer before the wait says it is being woken. ComfyUI is
    /// started by the first request and takes the better part of a minute to load.
    static let wakingAfter: TimeInterval = 4
    static let silentAfter: TimeInterval = 20

    /// What is happening to it, in the machine's own words where it has said any.
    public func line(now: Date = Date()) -> String {
        if let silentSince, isOut, confirmed {
            let quiet = now.timeIntervalSince(silentSince)
            if quiet >= Self.silentAfter {
                return ImageGenJobWords.silent(machine: endpoint.shortName, seconds: quiet)
            }
        }
        if endpoint.isCloud, let line = cloudLine(now: now) { return line }
        switch phase {
        case .sending:
            if let progress { return progress.line }
            return now.timeIntervalSince(askedAt) < Self.wakingAfter
                ? ImageGenProgress(stage: .queued(ahead: 0)).line
                : ImageGenJobWords.waking(machine: endpoint.shortName)
        case .waiting(let ahead):
            return ImageGenProgress(stage: .queued(ahead: ahead)).line
        case .painting:
            return progress?.line ?? ImageGenProgress(stage: .loading).line
        case .collecting:
            return ImageGenJobWords.collecting
        case .failed(let reason):
            return reason
        }
    }

    /// The cloud has no steps to tell of, so the wait there is told in the time that is left of it.
    private func cloudLine(now: Date) -> String? {
        if let notBefore, isPostponed(at: now) { return CloudWords.opens(at: notBefore, now: now) }
        guard phase == .painting else { return nil }
        return CloudWords.painting
    }

    /// How long it should still take, going by others like it. Nil once that has passed: nobody knows then.
    public func remaining(now: Date = Date()) -> TimeInterval? {
        guard phase == .painting, let startedAt, let expected else { return nil }
        let left = expected - now.timeIntervalSince(startedAt)
        return left >= 1 ? left : nil
    }

    /// How far along it is: the steps where the machine counts them, else the time it has had of the time
    /// one like it takes, which is never all of it before it is here.
    public func reached(now: Date = Date()) -> Double? {
        if let bar { return bar }
        guard phase == .painting, let startedAt, let expected, expected > 0 else { return nil }
        return min(0.95, max(0, now.timeIntervalSince(startedAt) / expected))
    }

    /// Seconds since the part of the wait it is in began: since the machine started on it, or since
    /// it was asked for while it stands in line.
    public func elapsed(now: Date = Date()) -> Int {
        max(0, Int(now.timeIntervalSince(startedAt ?? askedAt).rounded(.down)))
    }

    /// The line with its clock, for a stage and a tile alike.
    public func waitingLine(now: Date = Date()) -> String {
        guard isOut, !isPostponed(at: now) else { return line(now: now) }
        if endpoint.isCloud, phase == .painting, silentSince == nil {
            guard let left = remaining(now: now) else { return line(now: now) }
            return Localized.text("%@ · %@", line(now: now), CloudWords.aboutLeft(left))
        }
        return Localized.text("%@ · %@s", line(now: now), "\(elapsed(now: now))")
    }

    /// Drawn only once there is a count to draw it from.
    public var bar: Double? {
        switch phase {
        case .painting: return progress?.bar
        case .collecting: return 1
        case .sending, .waiting, .failed: return nil
        }
    }

    /// How many renders stand between it and the machine, when the machine has said.
    public var ahead: Int? {
        if case .waiting(let ahead) = phase { return ahead }
        return nil
    }
}

/// The words a job says that no other part of the Studio did already.
public enum ImageGenJobWords {
    public static func waking(machine: String) -> String {
        Localized.text("Waking %@", machine)
    }

    public static var collecting: String { Localized.text("Bringing the picture here") }

    public static func silent(machine: String, seconds: TimeInterval) -> String {
        Localized.text(
            "No word from %@ for %@. The render carries on there.", machine,
            ForgeClock.words(seconds))
    }

    /// The machine restarted, or somebody took the job out of its line, and it wrote no file: the
    /// one way a job is really gone.
    public static func lost(machine: String) -> String {
        Localized.text("%@ dropped this before it was painted", machine)
    }

    public static func stoppedThere(machine: String) -> String {
        Localized.text("Stopped on %@", machine)
    }

    public static func fileGone(machine: String) -> String {
        Localized.text("%@ no longer has this picture", machine)
    }

    public static func referenceGone(machine: String) -> String {
        Localized.text("%@ no longer has a picture this starts from", machine)
    }

    public static func noRoom(machine: String) -> String {
        Localized.text("There is no room here for the picture. It is in %@'s folder.", machine)
    }

    public static func notAnswering(machine: String) -> String {
        Localized.text("%@ is not answering", machine)
    }

    public static var tryAgain: String { Localized.text("Try again") }

    public static var putAway: String { Localized.text("Dismiss") }

    /// The control that asks for several at once.
    public static func several(_ count: Int) -> String { Localized.text("%@ variants", "\(count)") }

    public static var severalTitle: String { Localized.text("Variants") }

    public static var severalHint: String {
        Localized.text("The same words painted from different seeds, each one its own picture")
    }

    /// How many can be asked for in one press beyond the ordinary one.
    public static let severalCounts = [2, 4]

    /// What a press that joined the line says, where the stage itself did not move.
    public static func queued(ahead: Int) -> String {
        ahead <= 0
            ? Localized.text("Queued")
            : ahead == 1
                ? Localized.text("Queued behind 1 render")
                : Localized.text("Queued behind %@ renders", "\(ahead)")
    }

    public static func out(_ count: Int) -> String {
        count == 1
            ? Localized.text("1 picture on the way")
            : Localized.text("%@ pictures on the way", "\(count)")
    }

    public static var stopAll: String { Localized.text("Stop all") }

    public static var watch: String { Localized.text("Watch it paint") }
}

extension Calendar {
    /// The clock the machine's file names are written by, the same on every device that asks.
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()
}
