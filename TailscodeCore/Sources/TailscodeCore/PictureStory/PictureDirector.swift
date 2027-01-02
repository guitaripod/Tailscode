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
/// A device with a model of its own asks that one and never one on a server. Linux has none, so there the
/// person's own model names the scenes (`asksFiled`), and three things keep it from being at work for every
/// page that opens: a stretch is asked about only while the reader is near it (`near`), what was told is
/// on file and never asked for twice, and a model its server would have to load is left alone. When either
/// may write is In short's to say (`NeuralGistDesk`), so there is one switch and one home for the rules.
/// One stretch is out at a time, the newest first, because the page is read from the newest down.
public final class PictureDirector: @unchecked Sendable {
    public static let shared = PictureDirector(shelf: .standard, asksFiled: isWithoutDeviceModel)

    private static var isWithoutDeviceModel: Bool {
        #if os(Linux)
            true
        #else
            false
        #endif
    }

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
        /// The chat is one this computer only watches, so no model on another machine reads it.
        var staysHere: Bool
        /// The pictures the reader is near, or nil where every one of them counts.
        var near: ClosedRange<Int>?
        var pages: [PictureStoryShelf.Page]
        /// What the code cuts each stretch into, by where it begins, for as long as the turn stands.
        var outlines: [Int: [PictureStory.Scene]] = [:]
        var shownAt: Date
        var askedAt: Date?
        var took: TimeInterval = 0
        var failedAt: Date?
        /// Who is reading which stretch of it now, for the page that says so.
        var reader: (name: String, place: String, chapter: ClosedRange<Int>)?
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
    private let asksFiled: Bool
    private var entries: [String: Entry] = [:]
    private var busy = false
    private var wake: Task<Void, Never>?
    private var outcome: (@Sendable (String) -> Void)?
    private var observer: (any NSObjectProtocol)?
    private var understudy: (any PictureSceneModel)?

    init(
        desk: NeuralGistDesk = .shared, clock: @escaping @Sendable () -> Date = { Date() }, duty: DeviceModelDuty = .shared,
        shelf: PictureStoryShelf? = nil, asksFiled: Bool = false
    ) {
        self.asksFiled = asksFiled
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
    ///
    /// - Parameters:
    ///   - staysHere: the chat is one this computer only watches, so no model on another machine reads it.
    ///   - near: the pictures the reader is near, by their places in the turn. Only the stretches they are
    ///     in are asked about, so one that was flown past costs nothing. Nil asks for all of them in time.
    public func show(
        _ feed: PictureFeed, prompt: String? = nil, staysHere: Bool = false, near: ClosedRange<Int>? = nil
    ) -> PictureStory? {
        guard PictureStory.isWorthTelling(feed) else { return nil }
        let now = clock()
        let isNew = lock.withLock { entries[feed.turn] == nil }
        let filed = isNew && !desk.isMuted && isFiled ? shelf?.pages(for: feed.turn) ?? [] : []
        lock.withLock {
            if entries[feed.turn] == nil {
                entries[feed.turn] = Entry(
                    feed: feed, reel: PictureReel(feed), prompt: prompt, staysHere: staysHere, near: near,
                    pages: filed, shownAt: now)
                evict()
            } else if entries[feed.turn]?.feed != feed {
                entries[feed.turn]?.feed = feed
                entries[feed.turn]?.reel = PictureReel(feed)
                entries[feed.turn]?.outlines = [:]
            }
            entries[feed.turn]?.shownAt = now
            entries[feed.turn]?.staysHere = staysHere
            entries[feed.turn]?.near = near
            if let prompt { entries[feed.turn]?.prompt = prompt }
            if let reel = entries[feed.turn]?.reel { entries[feed.turn]?.pages.removeAll { !$0.stands(in: reel) } }
        }
        consider()
        return lock.withLock { story(of: feed.turn) }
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
                feed: feed, reel: reel, prompt: nil, staysHere: false, near: nil, pages: [page], shownAt: clock())
        }
        StoreNotice.post(Self.didChange, object: Change(feed.turn))
    }

    private func evict() {
        while entries.count > Self.heldTurns, let oldest = entries.min(by: { $0.value.shownAt < $1.value.shownAt }) {
            entries[oldest.key] = nil
        }
    }

    /// The told stretches with the agent's own words where nothing is told, in the turn's order. Called
    /// with the lock held.
    private func story(of turn: String) -> PictureStory? {
        guard let entry = entries[turn] else { return nil }
        let reel = entry.reel
        let newest = entry.pages.max { $0.from < $1.from }
        let reachesEnd = newest.map { $0.from == reel.chapters.last?.lowerBound } ?? false
        let author = newest.map { ($0.writer, $0.place) } ?? entry.reader.map { ($0.name, $0.place) }
        return PictureStory(
            title: newest?.told.title, now: reachesEnd ? newest?.told.now : nil,
            scenes: reel.chapters.flatMap { scenes(of: $0, in: turn) },
            byline: author.map { PictureStory.byline($0.0, $0.1) }, reading: entry.reader?.chapter)
    }

    /// One stretch: what was told of it, and what the turn has added since as one scene of its own.
    private func scenes(of chapter: ClosedRange<Int>, in turn: String) -> [PictureStory.Scene] {
        guard let entry = entries[turn] else { return [] }
        guard let page = entry.pages.first(where: { $0.from == chapter.lowerBound && $0.to <= chapter.upperBound })
        else {
            if let held = entry.outlines[chapter.lowerBound] { return held }
            let made = entry.reel.outline(chapter)
            entries[turn]?.outlines[chapter.lowerBound] = made
            return made
        }
        guard page.to < chapter.upperBound else { return page.told.scenes }
        return page.told.scenes + [entry.reel.scene((page.to + 1)...chapter.upperBound)]
    }

    /// The stretch that is owed next for a turn, the newest first: one that was never told, or the last
    /// one of a turn that has grown or ended since.
    private func owed(_ entry: Entry, at now: Date) -> (chapter: ClosedRange<Int>, wait: TimeInterval)? {
        let since = entry.askedAt.map { now.timeIntervalSince($0) } ?? .infinity
        for chapter in entry.reel.chapters.reversed() where entry.near?.overlaps(chapter) != false {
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
        let mayDevice = device?.mayTell == true
        let filed = [false: filed(staysHere: false), true: filed(staysHere: true)].compactMapValues { $0 }
        guard mayDevice || !filed.isEmpty else { return }
        let filedRests = filed.mapValues(desk.filedRest)
        let now = clock()
        enum Next {
            case tell(String, ClosedRange<Int>, ImageGenHelper?)
            case wait(TimeInterval)
        }
        let next = lock.withLock { () -> Next? in
            guard !busy else { return nil }
            var soonest: TimeInterval?
            for (key, entry) in entries.sorted(by: { $0.value.shownAt > $1.value.shownAt })
            where entry.shownAt > .distantPast {
                let helper = mayDevice ? nil : filed[entry.staysHere]
                guard mayDevice || helper != nil, let owed = owed(entry, at: now) else { continue }
                let rests = entry.failedAt.map { NeuralGistPolicy.afterFailure - now.timeIntervalSince($0) } ?? 0
                let wait = max(owed.wait, rests, helper == nil ? 0 : filedRests[entry.staysHere] ?? 0)
                if wait <= 0 {
                    busy = true
                    if let helper {
                        let teller = NeuralGistDesk.Teller.yours(helper)
                        entries[key]?.reader = (teller.name, teller.place, owed.chapter)
                    }
                    return .tell(key, owed.chapter, helper)
                }
                soonest = min(soonest ?? wait, wait)
            }
            return soonest.map(Next.wait)
        }
        switch next {
        case .tell(let key, let chapter, let helper): Task.detached { [self] in await tell(key, chapter, helper) }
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

    private func tell(_ key: String, _ chapter: ClosedRange<Int>, _ helper: ImageGenHelper?) async {
        let started = clock()
        guard let entry = lock.withLock({ entries[key] }) else {
            lock.withLock { busy = false }
            return
        }
        let written =
            if let helper { await ask(helper, entry, chapter) } else { await name(key, entry, chapter) }
        let took = clock().timeIntervalSince(started)
        var wasReading = false
        let pages = lock.withLock { () -> [PictureStoryShelf.Page]? in
            busy = false
            guard entries[key] != nil else { return nil }
            wasReading = entries[key]?.reader != nil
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
            if wasReading { StoreNotice.post(Self.didChange, object: Change(key)) }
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

    private func reads(_ key: String, _ name: String, _ place: String, _ chapter: ClosedRange<Int>) {
        lock.withLock { entries[key]?.reader = (name, place, chapter) }
        StoreNotice.post(Self.didChange, object: Change(key))
    }

    /// The person's own model, where it names scenes here and is not known to be out of memory.
    private func filed(staysHere: Bool) -> ImageGenHelper? {
        guard asksFiled, let helper = desk.writer(staysHere: staysHere), !desk.isKnownAsleep(helper) else { return nil }
        return helper
    }

    /// The person's own model names the scenes, where its server holds it in memory. An ask its server says
    /// is too long goes again with what the agent said cut shorter.
    private func ask(_ helper: ImageGenHelper, _ entry: Entry, _ chapter: ClosedRange<Int>) async -> Written {
        let rest = desk.filedRest(helper)
        if rest > 0 { return .held(rest) }
        guard await desk.ready(helper), let url = URL(string: helper.address + "/v1/chat/completions") else {
            return .held(nil)
        }
        let started = clock()
        defer { desk.restFiled(helper, since: started) }
        let teller = NeuralGistDesk.Teller.yours(helper)
        for limit in PictureStoryAsk.saidLimits {
            let ask = PictureStoryAsk.make(
                entry.reel, chapter: chapter, isOpen: entry.feed.isOpen, prompt: entry.prompt, limit: limit,
                isKeyed: true)
            do {
                let data = try await desk.transport.post(url, body: ask.body(model: helper.model))
                return ask.read(completion: data, reel: entry.reel)
                    .map { .told($0, name: teller.name, place: teller.place) } ?? .nothing
            } catch is NeuralGistTooLong {
                continue
            } catch {
                return .nothing
            }
        }
        return .nothing
    }

    /// The device's model names the scenes the code cut, and rests afterwards as it does after a telling.
    private func name(_ key: String, _ entry: Entry, _ chapter: ClosedRange<Int>) async -> Written {
        guard let device, device.mayTell else { return .held(nil) }
        if let wait = duty.wait(clock(), needsRest: device.needsRest) { return .held(wait) }
        guard !desk.isBusy, duty.begin() else { return .held(1) }
        reads(key, device.name, device.place, chapter)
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
