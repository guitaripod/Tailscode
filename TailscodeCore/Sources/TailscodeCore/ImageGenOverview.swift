import Foundation

/// Everything still on its way, for the places outside the Studio that say so: a Dock tile, a
/// taskbar entry, an Island. It is about the picture being painted and how many come after it.
public struct ImageGenOverview: Sendable, Equatable {
    /// How many pictures are still owed.
    public let out: Int
    /// The one being painted, or the next one when nothing has started.
    public let current: ImageGenJob?
    /// When the last of them should be here, from what pictures like them have been taking. Nil until
    /// every machine that owes one has begun, and while any of them is of a kind nobody has timed: a
    /// guess is never drawn as a promise.
    public let due: Date?

    public init(_ jobs: [ImageGenJob]) {
        let owed = jobs.filter(\.isOut)
        out = owed.count
        current = owed.first(where: \.isPainting) ?? owed.first
        due = Self.ending(of: owed)
    }

    public var isIdle: Bool { out == 0 }

    /// One machine paints one after another, and two of them work side by side.
    private static func ending(of owed: [ImageGenJob]) -> Date? {
        var ends: [Date] = []
        for line in Dictionary(grouping: owed, by: \.endpoint.address).values {
            let times = line.compactMap(\.expected)
            guard times.count == line.count, let began = line.compactMap(\.startedAt).min() else {
                return nil
            }
            ends.append(began.addingTimeInterval(times.reduce(0, +)))
        }
        return ends.max()
    }

    /// How far along the current picture is: the sampler's own count where the machine is saying
    /// it, else the time it has had of the time one like it takes. Never full before it is.
    public func fraction(now: Date = Date()) -> Double? {
        guard let current else { return nil }
        if let bar = current.bar { return bar }
        guard let started = current.startedAt, let expected = current.expected, expected > 0 else {
            return nil
        }
        return min(0.95, max(0, now.timeIntervalSince(started) / expected))
    }

    public var line: String { ImageGenJobWords.out(out) }

    /// The same as light round the edge of the way in to the Studio, in the vocabulary the video
    /// button already speaks. `landed` and `failed` are whether a picture ended either way with
    /// nobody looking and has not been looked at since.
    public func light(landed: Bool = false, failed: Bool = false, now: Date = Date()) -> ForgeLight {
        guard let current else { return failed ? .failed : landed ? .landed : .dark }
        switch current.phase {
        case .sending, .failed: return .waking
        case .waiting(let ahead): return ahead > 0 ? .waiting(ahead: ahead) : .waking
        case .collecting: return .saving
        case .painting:
            guard let reached = fraction(now: now) else { return .waking }
            return reached >= 1 ? .saving : .rendering(reached)
        }
    }
}

/// What a mark outside the window says about everything the Studio has out, pictures and a clip
/// alike: how far along the work in hand is, and how many are owed when it is more than one.
///
/// A picture speaks before a clip, because it is the one that will be here first. Progress is kept
/// to whole hundredths, so a mark is only drawn again when there is something new to draw.
public struct StudioMark: Sendable, Equatable {
    /// Nil when nothing is out, and nothing yet when the machine has not said how far it is.
    public let progress: Double?
    /// How many are owed, or none when it is a single one: a mark that says "1" says nothing.
    public let count: Int

    public static let quiet = StudioMark(progress: nil, count: 0)

    private init(progress: Double?, count: Int) {
        self.progress = progress
        self.count = count
    }

    public init(pictures: ImageGenOverview, clip: ForgeLight = .dark, now: Date = Date()) {
        let owed = pictures.out + (clip.isOut ? 1 : 0)
        guard owed > 0 else {
            self = .quiet
            return
        }
        let reached = pictures.isIdle ? Self.reached(clip) : pictures.fraction(now: now) ?? 0
        self.init(
            progress: (min(1, max(0, reached)) * 100).rounded() / 100, count: owed > 1 ? owed : 0)
    }

    private static func reached(_ clip: ForgeLight) -> Double {
        switch clip {
        case .rendering(let fraction): return fraction
        case .saving: return 1
        case .dark, .waking, .waiting, .landed, .failed: return 0
        }
    }
}

/// What a device says about a picture when nobody is looking at the Studio.
///
/// One notice for each press, however many pictures it asked for: each that lands updates it, and
/// only the last is worth a sound. It names the picture by the words that made it, and carries
/// enough of it for a button on the notice to work after the app has been closed.
public struct ImageGenArrival: Sendable, Equatable {
    public let id: String
    public let title: String
    public let body: String
    /// Whose it was: the surface that asked, so a notice opened goes back to it.
    public let owner: String
    public let picture: ImageGenPicture?
    /// Whether anything asked for in the same press is still to come.
    public let isLast: Bool
    public let kind: StudioNoticeKind
    /// The one that failed, by its name in the queue. It is still said, and can still be tried again, on
    /// what lands after it of the same press, until that very picture is asked for again or put away.
    public let failedJob: String?

    public typealias Answer = StudioNoticeKind.Answer

    /// What can be done from the notice itself.
    public var answers: [Answer] { kind.answers }

    /// One name for everything one press asked for.
    public static func id(of job: ImageGenJob) -> String { "image-" + (job.batch?.id ?? job.id) }

    public init(_ landing: ImageGenLanding) {
        let job = landing.job
        id = Self.id(of: job)
        title = Self.title(job)
        owner = job.owner
        picture = landing.picture
        isLast = landing.left == 0
        failedJob = landing.failed
        kind = landing.failed != nil ? .failed : job.batch == nil ? .picture : .pictures
        if let batch = job.batch {
            let here = batch.landed + 1
            body =
                here == batch.of
                ? Localized.text("All %@ are here", "\(here)")
                : Localized.text("%@ of %@ are here", "\(here)", "\(batch.of)")
        } else {
            body = Localized.text(
                "Painted in %@ on %@", ForgeClock.words(landing.picture.seconds),
                job.endpoint.shortName)
        }
    }

    public init?(failed job: ImageGenJob) {
        guard let reason = job.failure else { return nil }
        id = Self.id(of: job)
        title = Self.title(job)
        body = reason
        owner = job.owner
        picture = nil
        isLast = true
        kind = .failed
        failedJob = job.id
    }

    static func title(_ job: ImageGenJob) -> String {
        let words = job.ask.prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return words.isEmpty ? ImageGenEntryPoint.title : words.ellipsized(to: 72)
    }

    private enum Field {
        static let kind = "studio.kind"
        static let id = "studio.id"
        static let title = "studio.title"
        static let body = "studio.body"
        static let owner = "studio.owner"
        static let picture = "studio.picture"
    }

    /// The whole of it as plain words, for a notice to keep: a button may be pressed hours later, in
    /// an app that was started by the press.
    public var carried: [String: String] {
        var fields = [
            Field.kind: kind.rawValue, Field.id: id, Field.title: title, Field.body: body,
            Field.owner: owner,
        ]
        if let picture, let encoded = try? JSONEncoder().encode(picture) {
            fields[Field.picture] = String(decoding: encoded, as: UTF8.self)
        }
        return fields
    }

    /// All a notice can carry about a press nothing has landed of yet: enough to open it at that.
    public static func carried(id: String) -> [String: String] {
        [Field.kind: StudioNoticeKind.pictures.rawValue, Field.id: id]
    }

    /// Reads back what a notice kept, with its picture where the file is now.
    public init?(carried fields: [AnyHashable: Any]) {
        func words(_ field: String) -> String? { fields[field] as? String }
        guard let kind = words(Field.kind).flatMap(StudioNoticeKind.init(rawValue:)),
            let id = words(Field.id)
        else { return nil }
        self.kind = kind
        self.id = id
        title = words(Field.title) ?? ImageGenEntryPoint.title
        body = words(Field.body) ?? ""
        owner = words(Field.owner) ?? ImageGenQueue.mainOwner
        isLast = true
        failedJob = nil
        picture = words(Field.picture).flatMap {
            try? JSONDecoder().decode(ImageGenPicture.self, from: Data($0.utf8))
        }.map { $0.moved(to: ImageGenFiles.current($0.path)) }
    }
}

extension ImageGenPicture {
    /// The same picture where its file is now.
    func moved(to path: String) -> ImageGenPicture {
        guard path != self.path else { return self }
        var moved = ImageGenPicture(
            path: path, prompt: prompt, engine: engine, mode: mode, aspect: aspect, size: size,
            seconds: seconds, seed: seed, steps: steps, madeAt: madeAt, remoteName: remoteName,
            width: width, height: height)
        moved.ask = ask
        moved.machine = machine
        return moved
    }
}
