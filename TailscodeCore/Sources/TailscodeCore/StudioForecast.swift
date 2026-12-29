import Foundation

/// What a phone's system is given to say by itself, at a set time, about something that was still out when
/// the app was left.
///
/// An app that has left the screen is stopped within half a minute, and nothing starts it again when a
/// picture is ready. The machine that paints has no way to reach the phone, and iOS does not keep to the
/// moment a download was held back until: on an iPhone XS with iOS 18.7, of twelve that came due with the
/// app asleep or ended not one had been served twenty minutes later. A notice with a time on it needs
/// nobody awake: there it came on the second. So one is left for every press still out, and it says no more
/// than is known: that it should be ready, or that the machine had not answered yet.
public struct StudioForecast: Sendable, Equatable, Codable {
    public enum News: String, Sendable, Codable {
        /// All of it should be here.
        case ready
        /// The machine had not taken all of it when the app was stopped, and nobody goes on asking.
        case unanswered
        /// Cloud opens again, and what waits for that is asked for by whoever opens the app.
        case opens
    }

    /// The name of the notice it stands in for, so a landing that is heard after all takes its place.
    public let id: String
    public let title: String
    public let body: String
    public let news: News
    public let isClip: Bool
    public let at: Date

    /// Whether what iOS was given before this still does. One that has been said is not said again, and a
    /// moment that moved by less than anybody would notice is not worth telling iOS about.
    public func isCovered(by given: StudioForecast, now: Date = Date()) -> Bool {
        given.id == id && given.news == news
            && (given.at <= now || abs(given.at.timeIntervalSince(at)) < 2)
    }
}

extension StudioForecast {
    /// How long an app that has left the screen goes on hearing for itself, and a little over. Nothing is
    /// said for it before that.
    public static let awake: TimeInterval = 30

    /// One for each press, for when the last of what it asked for should be here. Nothing is said of a
    /// kind nobody has timed, nor of anything behind it in the same line.
    ///
    /// - Parameters:
    ///   - renderer: the machine the clip is made on, which may be the one that paints.
    ///   - left: when the app left the screen.
    public static func plan(
        _ pictures: [ImageGenJob], clip: ForgeJob? = nil, on renderer: ForgeEndpoint? = nil,
        clock: ImageGenClock = ImageGenClock(), left: Date, now: Date = Date()
    ) -> [StudioForecast] {
        let waiting = pictures.filter { $0.isPostponed(at: now) }
        var works = pictures.filter { $0.isOut && !$0.isPostponed(at: now) }
            .map { Work($0, clock: clock, now: now) }
        if let clip, clip.isBusy { works.append(Work(clip, on: renderer)) }
        let endings = endings(of: works, now: now)
        var presses: [String] = []
        for work in works where !presses.contains(work.press) { presses.append(work.press) }
        let opening = waiting.compactMap { job in
            job.notBefore.map {
                StudioForecast(
                    id: ImageGenArrival.id(of: job), title: ImageGenArrival.title(job), body: CloudWords.opened,
                    news: .opens, isClip: false, at: $0)
            }
        }
        var told = Set<String>()
        let plans = presses.compactMap { press -> StudioForecast? in
            let mine = works.indices.filter { works[$0].press == press }
            guard let first = mine.first.map({ works[$0] }) else { return nil }
            let heard = mine.map { works[$0].asked }.reduce(left, max).addingTimeInterval(awake)
            let news: News
            let at: Date
            if mine.contains(where: { !works[$0].isTaken }) {
                news = .unanswered
                at = max(heard, now.addingTimeInterval(5))
            } else {
                let ends = mine.compactMap { endings[$0] }
                guard ends.count == mine.count, let last = ends.max() else { return nil }
                news = .ready
                at = max(heard, last.addingTimeInterval(slack(over: last.timeIntervalSince(now))))
            }
            return StudioForecast(
                id: press, title: first.title,
                body: news == .ready
                    ? StudioCardWords.overdue : StudioCardWords.unanswered(machine: first.machineName),
                news: news, isClip: first.isClip, at: at)
        }
        return (plans + opening).filter { told.insert($0.id).inserted }
    }

    /// How much later than expected it is said. The longer it takes, the further off a guess can be, and
    /// one that comes true is worth a few seconds.
    private static func slack(over wait: TimeInterval) -> TimeInterval { min(30, max(4, wait / 10)) }

    /// When each of them should be done, or nil where nobody can say. A machine makes one thing after
    /// another, whoever asked, and two machines work side by side.
    private static func endings(of works: [Work], now: Date) -> [Date?] {
        var endings = [Date?](repeating: nil, count: works.count)
        var lines: [String: (free: Date?, length: Int)] = [:]
        let begun = works.indices.filter { works[$0].began != nil }
        let waiting = works.indices.filter { works[$0].began == nil }
            .sorted { works[$0].asked < works[$1].asked }
        for index in begun + waiting {
            let work = works[index]
            let line = lines[work.machine] ?? (free: now, length: 0)
            let others = max(0, work.ahead - line.length)
            endings[index] = work.end(after: line.free, others: others, now: now)
            lines[work.machine] = (endings[index], line.length + 1)
        }
        return endings
    }

    /// One thing a machine has been asked to make, and what is known of how long that takes.
    private struct Work {
        let press: String
        let title: String
        let machine: String
        let machineName: String
        let isClip: Bool
        /// Whether the machine has said it took it.
        let isTaken: Bool
        let asked: Date
        let began: Date?
        /// How many things the machine makes before it, whoever asked for them.
        let ahead: Int
        let takes: TimeInterval?
        /// How much of it is done, where the machine counts in even steps.
        let done: Double?

        /// A kind of picture nobody has timed on that machine is judged by what the same engine did at
        /// another size, or by its own pace once enough of it is there to tell.
        init(_ job: ImageGenJob, clock: ImageGenClock, now: Date) {
            press = ImageGenArrival.id(of: job)
            title = ImageGenArrival.title(job)
            machine = job.endpoint.displayHost
            machineName = job.endpoint.shortName
            isClip = false
            isTaken = job.confirmed || (job.endpoint.isCloud && job.attempted)
            asked = job.askedAt
            began = job.startedAt
            ahead = job.ahead ?? 0
            done = Self.done(job)
            takes = job.expected ?? clock.guess(job.ask, on: job.endpoint)
                ?? Self.pace(since: job.startedAt, done: job.bar, now: now)
        }

        /// A clip's bar counts the steps of a graph, and a single one of them can take most of the time,
        /// so it is trusted only once it is full.
        init(_ clip: ForgeJob, on renderer: ForgeEndpoint?) {
            press = ForgeArrival.id(of: clip)
            title = ForgeArrival.title(of: clip)
            machine = renderer?.displayHost ?? ""
            machineName = renderer?.shortName ?? ""
            isClip = true
            isTaken = clip.promptID != nil
            asked = clip.startedAt ?? .distantPast
            began = clip.ranAt
            if case .queued(let count) = clip.phase { ahead = count } else { ahead = 0 }
            done = clip.fraction == 1 ? 1 : nil
            takes = clip.expected
        }

        /// Nothing of a picture is there before the first step, and a machine that had put the model away
        /// takes its time getting to it.
        private static func done(_ job: ImageGenJob) -> Double? {
            switch job.progress?.stage {
            case .loading, .reading, .encoding: return 0
            default: return job.bar
            }
        }

        private static func pace(since began: Date?, done: Double?, now: Date) -> TimeInterval? {
            guard let began, let done, done >= 0.25 else { return nil }
            return now.timeIntervalSince(began) / done
        }

        /// Counted from now where the machine has said how far it is, else from when it began.
        func end(after free: Date?, others: Int, now: Date) -> Date? {
            if done == 1 { return now }
            guard let takes else { return nil }
            if let done { return now.addingTimeInterval(takes * (1 - done)) }
            if let began { return max(now, began.addingTimeInterval(takes)) }
            return free?.addingTimeInterval(takes * Double(others + 1))
        }
    }
}
