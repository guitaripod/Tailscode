import Foundation

/// What a device shows of the Studio outside the app, on a Lock Screen or in an Island: the picture or the
/// clip in hand, how many come after it, and when the last of them should be here.
///
/// It is written for a reader who will not be told anything more for a while. An app that has left the
/// screen is stopped within half a minute, so the card carries times rather than counts: a clock and a bar
/// drawn from them go on by themselves. The clock says how long it has been, which stays true however wrong
/// the guess was, and a guess that has come and gone is dropped for how far the machine says it is, where a step that was true once would stand still and lie. They are
/// about everything that is out, because the end of it is the one moment that stays true with nobody
/// writing the card again, and the one a notice makes a sound at.
///
/// Once nothing is out it says how the last of it ended, and goes on saying so until somebody has seen it.
public struct StudioCard: Codable, Hashable, Sendable {
    /// How it ended, on a card that is no longer about work.
    public struct Ending: Codable, Hashable, Sendable {
        /// The name of the notice about the same thing.
        public let id: String
        /// What it took, how many are here, or why there is none.
        public let note: String
        public let isFailure: Bool
    }

    /// What the machine is doing with it, or what it is waiting for.
    public var doing: String
    /// The words it is made from.
    public var words: String
    public var machine: String
    public var isClip: Bool
    /// Since when the machine has been at it, or at the first of the press it belongs to.
    public var since: Date?
    /// When all of it should be here, from what others like it have been taking. Nil until that is known.
    public var due: Date?
    /// Whether it was expected by now and is still being made, so nobody can say when it will be here.
    public var isLate: Bool?
    /// Whether a server on the machine wakes the app when all of it is over, so silence means it is not.
    public var isWatched: Bool?
    /// How far along it is, where there is no time to draw that from.
    public var reached: Double?
    /// How many more are owed once it is here.
    public var more: Int
    /// Nil while anything is out.
    public var ending: Ending?

    /// A picture that landed or did not, waiting to be looked at.
    public init(_ arrival: ImageGenArrival) {
        self.init(
            words: arrival.title, doing: arrival.kind.hidden, isClip: false,
            ending: Ending(
                id: arrival.id, note: Self.short(arrival.body), isFailure: arrival.failedJob != nil))
    }

    /// The same of a clip.
    public init(_ arrival: ForgeArrival) {
        let isFailure = arrival.asset == nil
        self.init(
            words: arrival.title,
            doing: isFailure ? Localized.text("Video: the last render failed") : StudioNoticeKind.clip.hidden, isClip: true,
            ending: Ending(id: arrival.id, note: Self.short(arrival.body), isFailure: isFailure))
    }

    private init(words: String, doing: String, isClip: Bool, ending: Ending) {
        self.words = words
        self.doing = doing
        self.isClip = isClip
        self.ending = ending
        machine = ""
        more = 0
    }

    /// Pictures speak before a clip, because they are here first. Nil when nothing is out.
    public init?(
        pictures: ImageGenOverview, clip: ForgeJob? = nil, clipMachine: String? = nil, isWatched: Bool = false,
        now: Date = Date()
    ) {
        let clipIsOut = clip?.isBusy == true
        if let job = pictures.current {
            isClip = false
            words = Self.short(job.ask.prompt)
            machine = job.endpoint.shortName
            since = job.startedAt.map { job.batch?.began ?? $0 }
            due = Self.ahead(pictures.due, of: now)
            isLate = pictures.due != nil && due == nil
            reached = due == nil ? job.bar.map(Self.tenths) : nil
            more = pictures.out - 1 + (clipIsOut ? 1 : 0)
            doing = Self.doing(job, now: now)
        } else if let clip, clipIsOut {
            isClip = true
            words = Self.short(clip.recipe.prompt)
            machine = clipMachine ?? ""
            since = clip.ranAt
            due = Self.ahead(clip.due, of: now)
            isLate = clip.due != nil && due == nil
            reached = due == nil ? clip.fraction.map(Self.tenths) : nil
            more = 0
            doing = Self.doing(clip, on: machine)
        } else {
            return nil
        }
        self.isWatched = isWatched
    }

    /// A guess that is still to come. One that has passed was wrong.
    private static func ahead(_ due: Date?, of now: Date) -> Date? { due.flatMap { $0 > now ? $0 : nil } }

    /// The part of the work it is in, without the count that would be wrong a second later and without its
    /// last moment, which is over before a card that says so has been drawn.
    private static func doing(_ job: ImageGenJob, now: Date) -> String {
        switch job.phase {
        case .painting, .collecting: return ImageGenProgress(stage: .painting).line
        case .sending: return job.line(now: now)
        case .waiting, .failed: return job.line(now: job.askedAt)
        }
    }

    private static func doing(_ clip: ForgeJob, on machine: String) -> String {
        switch clip.phase {
        case .running: return Localized.text("Rendering")
        case .submitting where !clip.isRecovered && !machine.isEmpty:
            return Localized.text("Waking %@", machine)
        default: return clip.subtitle
        }
    }

    /// When the card has something else to say of itself, with nobody having said anything: a machine
    /// that has not taken the job by then is being woken.
    public static func changes(after job: ImageGenJob?) -> Date? {
        guard let job, job.phase == .sending, job.progress == nil else { return nil }
        return job.askedAt.addingTimeInterval(ImageGenJob.wakingAfter)
    }

    /// As much of the words as two lines hold. A written-out brief runs to pages, and the system takes no
    /// card of more than four kilobytes.
    private static func short(_ words: String) -> String {
        words.split(whereSeparator: \.isWhitespace).prefix(60).joined(separator: " ").ellipsized(to: 160)
    }

    private static func tenths(_ fraction: Double) -> Double { (fraction * 10).rounded(.down) / 10 }

    /// Which machine, to be said beside what it is doing. Nil while that names it already, as one being
    /// woken is.
    public var place: String? { machine.isEmpty || doing.contains(machine) ? nil : machine }

    /// The time from the start of it to when it should be here, or nil while either is unknown.
    public var span: ClosedRange<Date>? {
        guard let since, let due, due > since else { return nil }
        return since...due
    }

    /// From when on the card can only say that it should be ready: a little after it was due, or a couple of
    /// minutes from now for one nobody can time. iOS takes no moment closer than two minutes from when it was
    /// last written. Where a server wakes the app at the end, silence says that it is still being made, and
    /// the card doubts that only after far longer than the guess.
    public func staleAt(now: Date = Date()) -> Date {
        guard isWatched == true else {
            return due.map { max($0, now).addingTimeInterval(4) } ?? now.addingTimeInterval(120)
        }
        let guess = span.map { $0.upperBound.timeIntervalSince($0.lowerBound) } ?? 0
        return max(due ?? now, now).addingTimeInterval(max(Self.patience, guess * 2))
    }

    private static let patience: TimeInterval = 600

    /// The time a ring with no room for words is drawn over: it is three quarters round when the guess comes
    /// true, because one that stands full reads as done.
    public var ringSpan: ClosedRange<Date>? {
        span.map { $0.lowerBound...$0.upperBound.addingTimeInterval($0.upperBound.timeIntervalSince($0.lowerBound) / 3) }
    }
}

public enum StudioCardWords {
    public static func more(_ count: Int) -> String { Localized.text("+%@ more", "\(count)") }
    /// Said once it was due and nothing has been heard since.
    public static var overdue: String { Localized.text("Should be ready. Tap to see it.") }
    /// Said of something the machine had not taken when the app was stopped.
    public static func unanswered(machine: String) -> String {
        machine == CloudWords.name
            ? CloudWords.waitsForApp : Localized.text("%@ has not picked this up yet. Tap to try again.", machine)
    }
}
