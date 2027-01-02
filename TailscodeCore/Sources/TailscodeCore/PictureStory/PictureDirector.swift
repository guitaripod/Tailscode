import Foundation

/// The model inside a device naming the scenes of a turn's pictures. The one that tells turns in
/// short does this too (`NeuralGistDesk.useDevice`), so a client hands over one model for both.
public protocol PictureSceneModel: NeuralGistDeviceModel {
    /// Writes the names an ask wants, shortened until it fits: `make` builds the ask with what
    /// the agent said cut to that many characters. Nil when nothing was written.
    func direct(fitting make: @escaping @Sendable (Int) -> PictureStoryAsk?) async -> (ask: PictureStoryAsk, text: String)?
}

/// Who turns a turn's pictures into a story, and when. A client that shows a turn's pictures says so
/// (`show`), draws what it is given, and asks again when `didChange` names the turn. It is asked only
/// while the page is open, so a chat full of pictures costs no model anything.
///
/// Only the model inside the device is asked, and never one on a server, the person's own among them: a
/// page is opened far too often for a card in another room to be kept at work by it. When it may write is
/// In short's to say (`NeuralGistDesk`), so there is one switch and one home for the rules: the app in
/// front, the device cool and not saving power. One stretch is out at a time, the newest first, because
/// the page is read from the newest down.
public final class PictureDirector: @unchecked Sendable {
    public static let shared = PictureDirector(shelf: .standard)
    /// Posted when what is held for a turn changed. Its object is a `Change` naming the turn, or nil for
    /// every turn.
    public static let didChange = Notification.Name("tailscode.pictureStory.didChange")

    private final class Change: Sendable {
        let turn: String
        init(_ turn: String) { self.turn = turn }
    }

    /// Whether a posted change is about a turn.
    public static func isAbout(_ turn: String, _ note: Notification) -> Bool {
        (note.object as? Change).map { $0.turn == turn } ?? true
    }

    /// Pictures a running turn grows by before its last stretch is told again.
    static let growth = 3
    static let heldTurns = 12

    private struct Entry {
        var feed: PictureFeed
        var reel: PictureReel
        var prompt: String?
        var pages: [PictureStoryShelf.Page]
        var shownAt: Date
        var askedAt: Date?
        var took: TimeInterval = 0
        var failedAt: Date?
        /// Who is reading a stretch of it now, for the line that says so.
        var reader: (name: String, place: String)?
    }

    private enum Written {
        case told(PictureStoryAsk.Told, name: String, place: String)
        case nothing
        /// Nobody was asked: when to look again, or nil to wait until something says it may.
        case held(TimeInterval?)
    }

    private let lock = NSLock()
    private let desk: NeuralGistDesk
    private let clock: @Sendable () -> Date
    private let duty: DeviceModelDuty
    private let shelf: PictureStoryShelf?
    private var entries: [String: Entry] = [:]
    private var busy = false
    private var wake: Task<Void, Never>?
    private var outcome: (@Sendable (String) -> Void)?
    private var observer: (any NSObjectProtocol)?
    private var understudy: (any PictureSceneModel)?

    init(
        desk: NeuralGistDesk = .shared, clock: @escaping @Sendable () -> Date = { Date() }, duty: DeviceModelDuty = .shared,
        shelf: PictureStoryShelf? = nil
    ) {
        self.desk = desk
        self.clock = clock
        self.duty = duty
        self.shelf = shelf
        observer = NotificationCenter.default.addObserver(forName: NeuralGistDesk.didChange, object: nil, queue: nil) {
            [weak self] note in if note.object == nil { self?.consider() }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    /// Said once per ask's ending, for a client's diagnostics: never a word of the turn or its story.
    public var onOutcome: (@Sendable (String) -> Void)? {
        get { lock.withLock { outcome } }
        set { lock.withLock { outcome = newValue } }
    }

    #if DEBUG
        /// Has a stand-in write instead of the device's own model, for a staged screen. Nothing it writes is filed, and
        /// nothing on file is shown, so each launch sees the story being written.
        public func stage(_ model: any PictureSceneModel) {
            lock.withLock { understudy = model }
        }
    #endif

    /// Who writes: the model inside this device, where there is one that names scenes.
    private var device: (any PictureSceneModel)? {
        lock.withLock { understudy } ?? desk.standIn as? any PictureSceneModel
    }

    private var isFiled: Bool { lock.withLock { understudy == nil } && !desk.isPinned }

    /// The story of the pictures a page is showing, as far as it is told, with what is not told yet
    /// standing on the agent's own words. Asks for the rest when a model may be asked.
    /// What is read never leaves the device.
    public func show(_ feed: PictureFeed, prompt: String? = nil) -> PictureStory? {
        guard PictureStory.isWorthTelling(feed) else { return nil }
        let now = clock()
        let isNew = lock.withLock { entries[feed.turn] == nil }
        let filed = isNew && !desk.isMuted && isFiled ? shelf?.pages(for: feed.turn) ?? [] : []
        lock.withLock {
            if entries[feed.turn] == nil {
                entries[feed.turn] = Entry(
                    feed: feed, reel: PictureReel(feed), prompt: prompt, pages: filed, shownAt: now)
                evict()
            } else if entries[feed.turn]?.feed != feed {
                entries[feed.turn]?.feed = feed
                entries[feed.turn]?.reel = PictureReel(feed)
            }
            entries[feed.turn]?.shownAt = now
            if let prompt { entries[feed.turn]?.prompt = prompt }
            if let reel = entries[feed.turn]?.reel { entries[feed.turn]?.pages.removeAll { !$0.stands(in: reel) } }
        }
        consider()
        return lock.withLock { entries[feed.turn].map(Self.story) }
    }

    /// The page was put away: nothing more is asked for its turn until it is shown again.
    public func putAway(_ turn: String) {
        lock.withLock { entries[turn]?.shownAt = .distantPast }
    }

    /// Puts a story's words in that no model here wrote: a check's and a staged screen's, which read the
    /// same on every machine. Each scene is its words, its last picture, the one it leads with and the
    /// one that was wrong, counted from one.
    public func place(
        title: String, now: String, scenes: [(says: String, saw: String, to: Int, lead: Int, before: Int)],
        writer: String, on machine: String, for feed: PictureFeed
    ) {
        let reel = PictureReel(feed)
        guard let last = reel.frames.last else { return }
        var from = 0
        let made = scenes.map { scene in
            defer { from = scene.to }
            return PictureStory.Scene(
                says: scene.says, saw: scene.saw, from: from, to: scene.to - 1, lead: scene.lead - 1,
                before: scene.before > 0 ? scene.before - 1 : nil, isModelWritten: true)
        }
        let page = PictureStoryShelf.Page(
            from: 0, to: reel.frames.count - 1, lastPicture: last.picture.id, wasOpen: feed.isOpen,
            told: PictureStoryAsk.Told(title: title, now: now, scenes: made), writer: writer, place: machine)
        lock.withLock {
            entries[feed.turn] = Entry(
                feed: feed, reel: reel, prompt: nil, pages: [page], shownAt: clock())
        }
        StoreNotice.post(Self.didChange, object: Change(feed.turn))
    }

    private func evict() {
        while entries.count > Self.heldTurns, let oldest = entries.min(by: { $0.value.shownAt < $1.value.shownAt }) {
            entries[oldest.key] = nil
        }
    }

    /// The told stretches with the agent's own words where nothing is told, in the turn's order.
    private static func story(_ entry: Entry) -> PictureStory {
        let reel = entry.reel
        let newest = entry.pages.max { $0.from < $1.from }
        let reachesEnd = newest.map { $0.from == reel.chapters.last?.lowerBound } ?? false
        let author = newest.map { ($0.writer, $0.place) } ?? entry.reader.map { ($0.name, $0.place) }
        return PictureStory(
            title: newest?.told.title, now: reachesEnd ? newest?.told.now : nil,
            scenes: reel.chapters.flatMap { scenes(of: $0, in: entry) },
            byline: author.map { PictureStory.byline($0.0, $0.1) }, isWriting: entry.reader != nil)
    }

    /// One stretch: what was told of it, and what the turn has added since as one scene of its own.
    private static func scenes(of chapter: ClosedRange<Int>, in entry: Entry) -> [PictureStory.Scene] {
        guard let page = entry.pages.first(where: { $0.from == chapter.lowerBound && $0.to <= chapter.upperBound })
        else { return entry.reel.outline(chapter) }
        guard page.to < chapter.upperBound else { return page.told.scenes }
        return page.told.scenes + [entry.reel.scene((page.to + 1)...chapter.upperBound)]
    }

    /// The stretch that is owed next for a turn, the newest first: one that was never told, or the last
    /// one of a turn that has grown or ended since.
    private func owed(_ entry: Entry, at now: Date) -> (chapter: ClosedRange<Int>, wait: TimeInterval)? {
        let since = entry.askedAt.map { now.timeIntervalSince($0) } ?? .infinity
        for chapter in entry.reel.chapters.reversed() {
            guard let page = entry.pages.first(where: { $0.from == chapter.lowerBound }) else { return (chapter, 0) }
            let isLast = chapter.upperBound == entry.reel.frames.count - 1
            if page.to == chapter.upperBound {
                if isLast, page.wasOpen, !entry.feed.isOpen { return (chapter, 0) }
                continue
            }
            if !entry.feed.isOpen || !isLast { return (chapter, 0) }
            guard chapter.upperBound - page.to >= Self.growth else { continue }
            return (chapter, max(0, NeuralGistPolicy.wait(afterTaking: entry.took) - since))
        }
        return nil
    }

    /// Starts the stretch that is owed next, or wakes itself when it is due.
    private func consider() {
        guard device?.mayTell == true else { return }
        let now = clock()
        enum Next {
            case tell(String, ClosedRange<Int>)
            case wait(TimeInterval)
        }
        let next = lock.withLock { () -> Next? in
            guard !busy else { return nil }
            var soonest: TimeInterval?
            for (key, entry) in entries.sorted(by: { $0.value.shownAt > $1.value.shownAt })
            where entry.shownAt > .distantPast {
                guard let owed = owed(entry, at: now) else { continue }
                let rests = entry.failedAt.map { NeuralGistPolicy.afterFailure - now.timeIntervalSince($0) } ?? 0
                let wait = max(owed.wait, rests)
                if wait <= 0 {
                    busy = true
                    return .tell(key, owed.chapter)
                }
                soonest = min(soonest ?? wait, wait)
            }
            return soonest.map(Next.wait)
        }
        switch next {
        case .tell(let key, let chapter): Task.detached { [self] in await tell(key, chapter) }
        case .wait(let seconds): wake(after: seconds)
        case nil: break
        }
    }

    private func wake(after seconds: TimeInterval) {
        let task = Task.detached { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.5, seconds)))
            guard !Task.isCancelled else { return }
            self?.consider()
        }
        let old = lock.withLock { () -> Task<Void, Never>? in
            defer { wake = task }
            return wake
        }
        old?.cancel()
    }

    private func tell(_ key: String, _ chapter: ClosedRange<Int>) async {
        let started = clock()
        guard let entry = lock.withLock({ entries[key] }) else {
            lock.withLock { busy = false }
            return
        }
        let written = await name(key, entry, chapter)
        let took = clock().timeIntervalSince(started)
        let pages = lock.withLock { () -> [PictureStoryShelf.Page]? in
            busy = false
            guard entries[key] != nil else { return nil }
            entries[key]?.reader = nil
            switch written {
            case .told(let told, let name, let place):
                entries[key]?.askedAt = clock()
                entries[key]?.took = took
                entries[key]?.failedAt = nil
                entries[key]?.pages.removeAll { $0.from == chapter.lowerBound }
                entries[key]?.pages.append(
                    PictureStoryShelf.Page(
                        from: chapter.lowerBound, to: chapter.upperBound,
                        lastPicture: entry.reel.frames[chapter.upperBound].picture.id, wasOpen: entry.feed.isOpen,
                        told: told, writer: name, place: place))
                return entries[key]?.pages
            case .nothing:
                entries[key]?.failedAt = clock()
                return nil
            case .held:
                return nil
            }
        }
        say(written, pictures: chapter.count, took: took)
        if case .held(let wait) = written {
            if let wait { wake(after: wait) }
            return
        }
        if let pages, isFiled { shelf?.keep(pages, for: key) }
        StoreNotice.post(Self.didChange, object: Change(key))
        consider()
    }

    private func say(_ written: Written, pictures: Int, took: TimeInterval) {
        guard let note = onOutcome else { return }
        let seconds = String(format: "%.1f", took)
        switch written {
        case .told(let told, let name, _):
            note("picture story: \(pictures) pictures in \(told.scenes.count) scenes by \(name), \(seconds) s")
        case .nothing: note("picture story: nothing came of \(pictures) pictures, \(seconds) s")
        case .held(nil): note("picture story: waits, no model may write now")
        case .held: break
        }
    }

    private func reads(_ key: String, _ name: String, _ place: String) {
        lock.withLock { entries[key]?.reader = (name, place) }
        StoreNotice.post(Self.didChange, object: Change(key))
    }

    /// The device's model names the scenes the code cut, and rests afterwards as it does after a telling.
    private func name(_ key: String, _ entry: Entry, _ chapter: ClosedRange<Int>) async -> Written {
        guard let device, device.mayTell else { return .held(nil) }
        if let wait = duty.wait(clock(), needsRest: device.needsRest) { return .held(wait) }
        guard !desk.isBusy, duty.begin() else { return .held(1) }
        reads(key, device.name, device.place)
        let started = clock()
        let told = await device.direct { limit in
            PictureStoryAsk.make(
                entry.reel, chapter: chapter, isOpen: entry.feed.isOpen, prompt: entry.prompt, limit: limit)
        }
        let took = clock().timeIntervalSince(started)
        duty.end(
            restingUntil: clock().addingTimeInterval(NeuralGistDevicePolicy.rest(afterTaking: took, warm: device.isWarm)))
        return told.flatMap { $0.ask.read($0.text, reel: entry.reel) }
            .map { .told($0, name: device.name, place: device.place) } ?? .nothing
    }
}
