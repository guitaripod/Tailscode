import Foundation

/// The card written from what the Studio has in hand, and from what it just finished.
extension StudioCard {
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
}

extension StudioCardWords {
    /// Said of something the machine had not taken when the app was stopped.
    public static func unanswered(machine: String) -> String {
        machine == CloudWords.name
            ? CloudWords.waitsForApp : Localized.text("%@ has not picked this up yet. Tap to try again.", machine)
    }
}
