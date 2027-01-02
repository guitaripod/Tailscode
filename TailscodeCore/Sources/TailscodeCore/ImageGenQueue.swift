import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Something that happened to a picture that was asked for, in the order it happened.
public enum ImageGenQueueEvent: Sendable {
    /// Asked for, taken, moved up the line, begun, or handed to another surface: anything a tile or
    /// a stage is drawn again for.
    case moved(ImageGenJob)
    /// A step further through the one being painted, and nothing else.
    case progressed(ImageGenJob)
    /// The machine's own sketch of the picture so far.
    case sketched(ImageGenJob, ImageGenPreviewFrame)
    case landed(ImageGenLanding)
    case failed(ImageGenJob)
    /// Stopped or put away by whoever is holding this device.
    case removed(ImageGenJob)

    public var job: ImageGenJob {
        switch self {
        case .moved(let job), .progressed(let job), .sketched(let job, _), .failed(let job),
            .removed(let job):
            return job
        case .landed(let landing):
            return landing.job
        }
    }

    /// The failure somebody has just seen to, by asking for that picture again or by putting it away.
    /// One that only changed hands, because the pane that asked was closed, is as much news as before.
    public var seenTo: ImageGenJob? {
        switch self {
        case .moved(let job): return job.isOut ? job : nil
        case .removed(let job): return job
        case .progressed, .sketched, .landed, .failed: return nil
        }
    }
}

/// A picture that arrived: the job it answers, the file it was written to here, and the bytes, so
/// whoever draws it first does not have to read them back.
public struct ImageGenLanding: Sendable {
    public let job: ImageGenJob
    public let picture: ImageGenPicture
    public let data: Data
    /// How many of the pictures asked for in the same press are still on their way.
    public let left: Int
    /// One of the same press that did not arrive and that nobody has seen to yet, by its name here.
    public let failed: String?

    public init(
        job: ImageGenJob, picture: ImageGenPicture, data: Data, left: Int, failed: String? = nil
    ) {
        self.job = job
        self.picture = picture
        self.data = data
        self.left = left
        self.failed = failed
    }
}

/// Every picture this device has asked for and not yet got, on however many machines, followed
/// until it lands.
///
/// The machine keeps the line, not this app: a job is posted the moment it is asked for, so the
/// card starts the next picture while a phone is locked in a pocket, and this only has to notice
/// when each is done. Every job is written down before it is sent and is followed by name, so an
/// app that is closed, killed or offline for an hour picks up exactly where the machine is, and a
/// job sent just before the connection dropped is looked for before it is ever sent again.
///
/// Each machine has a sender, which puts jobs on it in the order they were asked for, and a watcher,
/// which asks where they all stand in one question. A socket is held only for the job being painted
/// and the one after it, for the sketch, the step and the instant it is over; what decides an
/// outcome is always what the machine has on file.
public final class ImageGenQueue: @unchecked Sendable {
    /// The one queue an app has. Anything else is a test's.
    public static let shared = ImageGenQueue()
    /// The Studio itself, which outlives every pane that ever asked for a picture.
    public static let mainOwner = "studio"

    /// What a pane of the grid asks under. The layout brings the pane back by the same name after a
    /// relaunch, and what it was waiting for comes back to it.
    public static func owner(of pane: PaneID) -> String { "pane-" + pane.raw }

    /// How long a failure nobody has answered stays on the shelf. What it started from is kept for as
    /// long as it is there.
    static let remembered: TimeInterval = 7 * 86_400

    /// How often it asks and how long it goes on asking, in seconds.
    public struct Tempo: Sendable {
        /// The machine has just said the picture is done.
        public var settled = 0.2
        /// One of these is being painted, or is next.
        public var near = 1.5
        /// All of them are further back.
        public var far = 4.0
        /// The first wait after a machine did not answer; it doubles from there to `quiet`.
        public var silent = 2.0
        public var quiet = 20.0
        /// How long a machine is given to wake before a job that never reached it gives up.
        public var waking = 180.0
        /// The same for a machine that turns the connection away, which waking does not do.
        public var refused = 30.0
        /// How many looks in a row must find no trace of a job before its file is looked for.
        public var misses = 3
        /// How old a job may be before a machine that does not answer is given up on. It is given
        /// `waking` all the same, because one asked after a night's silence may only be asleep.
        public var lifetime = 86_400.0
        /// How long until the cloud is asked again about a picture it is still painting.
        public var cloud = 4.0

        public init() {}
    }

    let tempo: Tempo
    let readiness: MediaReadiness
    private let ledger: ImageGenLedger
    private let shelve: @Sendable (Data, ImageGenJob) -> String?
    /// Where the pictures only this device has are kept, asked for when one lands: which folder that is may be
    /// said after the queue is made.
    private let vault: @Sendable (PaintSource) -> PictureVault?
    private let lock = NSLock()
    private let pen = NSLock()
    private let mail = DispatchQueue(label: "tailscode.image-queue.mail", qos: .userInitiated)
    private var state = State()

    struct Loop {
        let token = UUID()
        var task: Task<Void, Never>?
    }

    struct Socket {
        let remoteID: String
        let task: URLSessionWebSocketTask
        let reader: Task<Void, Never>
    }

    struct State {
        var loaded = false
        var resting = false
        var jobs: [ImageGenJob] = []
        var clock = ImageGenClock()
        var owners: [String: @Sendable (ImageGenQueueEvent) -> Void] = [:]
        var watchers: [UUID: @Sendable (ImageGenQueueEvent) -> Void] = [:]
        var senders: [String: Loop] = [:]
        var lookouts: [String: Loop] = [:]
        var collectors: [String: Loop] = [:]
        var sockets: [String: Socket] = [:]
        var bells: [String: ImageGenBell] = [:]
        /// Jobs the socket has already said are over, by the machine's name for them.
        var settled: Set<String> = []
        var misses: [String: Int] = [:]
        var landing: Set<String> = []
        var hold: (@Sendable () -> @Sendable () -> Void)?
        var painter: (any CloudPainter)?
        /// What paints the pictures this device makes itself, set once by the app that has one.
        var deviceEngine: (any DeviceImageEngine)?
        /// What one of each size has been taking for everybody, until this device has timed its own.
        var cloudTimes: [CloudSize: TimeInterval] = [:]
    }

    public init(
        ledger: ImageGenLedger = .shared, readiness: MediaReadiness = .shared,
        tempo: Tempo = Tempo(),
        shelve: @escaping @Sendable (Data, ImageGenJob) -> String? = {
            ImageGenFiles.write($0, engine: $1.ask.engine, mark: String($1.remoteID.prefix(6)))
        },
        vault: @escaping @Sendable (PaintSource) -> PictureVault? = PictureVault.of
    ) {
        self.ledger = ledger
        self.readiness = readiness
        self.tempo = tempo
        self.shelve = shelve
        self.vault = vault
    }

    func locked<Value>(_ body: (inout State) -> Value) -> Value {
        lock.withLock { body(&state) }
    }

    /// Hands one event to whoever it concerns. Called with the lock held, so events leave in the
    /// order things happened, and delivered off it, so a listener may ask the queue anything.
    func post(_ event: ImageGenQueueEvent, in state: State) {
        let owner = state.owners[event.job.owner]
        let watchers = Array(state.watchers.values)
        guard owner != nil || !watchers.isEmpty else { return }
        mail.async {
            owner?(event)
            for hear in watchers { hear(event) }
        }
    }

    /// Writes the jobs down as they stand. Whoever writes last writes the newest, because what is
    /// written is read inside the same turn.
    private func save() {
        pen.withLock {
            let jobs = locked { $0.jobs }
            ledger.write(jobs.isEmpty ? nil : jobs, on: .jobs)
        }
    }

    /// Reads what was written down, once. A second caller waits for the first rather than going on
    /// without it, because whatever it saved next would be written over the jobs on file.
    private func load() {
        guard !locked({ $0.loaded }) else { return }
        pen.withLock {
            guard !locked({ $0.loaded }) else { return }
            let now = Date()
            let jobs = (ledger.read(.jobs, as: [ImageGenJob].self) ?? []).filter {
                !Self.isForgotten($0, at: now)
            }
            let clock: ImageGenClock = ledger.read(.clock) ?? ImageGenClock()
            locked { state in
                state.clock = clock
                state.jobs = Self.lookedOver(jobs)
                state.loaded = true
            }
        }
    }
}

extension ImageGenQueue {
    /// Hears everything that happens to the pictures one surface asked for. One listener for each
    /// owner, the newest.
    public func listen(_ owner: String, _ hear: @escaping @Sendable (ImageGenQueueEvent) -> Void) {
        load()
        locked { $0.owners[owner] = hear }
    }

    /// Hears everything that happens to every picture, for whatever speaks for the app as a whole:
    /// its notifications, its icon, a Live Activity.
    @discardableResult
    public func watch(_ hear: @escaping @Sendable (ImageGenQueueEvent) -> Void) -> UUID {
        load()
        let token = UUID()
        locked { $0.watchers[token] = hear }
        return token
    }

    public func unwatch(_ token: UUID) {
        locked { $0.watchers[token] = nil }
    }

    /// Jobs as they were written down, where the app was last ended in the middle of a picture the device
    /// was painting. Painting it again by itself could end the app again, every time it is opened, so all
    /// the device had to paint is failed and waits to be asked for.
    private static func lookedOver(_ jobs: [ImageGenJob]) -> [ImageGenJob] {
        guard jobs.contains(where: { $0.endpoint.isDevice && $0.phase == .painting }) else { return jobs }
        return jobs.map { job in
            guard job.endpoint.isDevice, job.isOut else { return job }
            var job = job
            job.phase = .failed(DeviceImageError.appEnded.sentence)
            job.progress = nil
            return job
        }
    }

    /// The app goes behind others, where the device may not paint: what it was painting is written down as
    /// waiting at once, while iOS still runs the app, so that it is painted again and not taken for one
    /// that ended it.
    public func putDeviceDown() {
        let isChanged = locked { state -> Bool in
            let painted = state.jobs.indices.filter {
                state.jobs[$0].endpoint.isDevice && state.jobs[$0].phase == .painting
            }
            for index in painted {
                state.jobs[index].phase = .sending
                state.jobs[index].startedAt = nil
                state.jobs[index].progress = nil
                post(.moved(state.jobs[index]), in: state)
            }
            return !painted.isEmpty
        }
        if isChanged { save() }
    }

    /// Files what paints on this device, or nil where nothing does.
    public func setDeviceEngine(_ engine: (any DeviceImageEngine)?) {
        locked { $0.deviceEngine = engine }
    }

    /// What paints on this device, once everything it paints with is here.
    public var readyDeviceEngine: (any DeviceImageEngine)? {
        locked { $0.deviceEngine }.flatMap { $0.isReady ? $0 : nil }
    }

    /// Somebody is writing what this machine is to paint. A machine elsewhere is woken by the job
    /// itself; the device opens its model while the words are still being written.
    public func expect(on endpoint: ImageGenEndpoint) {
        guard endpoint.isDevice else { return }
        locked { $0.deviceEngine }?.expect()
    }

    /// A surface is going away. What it asked for goes on being painted and lands in the Studio:
    /// closing a pane was never a way of saying the picture is not wanted.
    public func leave(_ owner: String) {
        guard owner != Self.mainOwner else { return }
        let moved = locked { state -> Bool in
            state.owners[owner] = nil
            return adopt(in: &state) { $0.owner == owner }
        }
        if moved { save() }
    }

    /// Gives the Studio every job that has nobody else.
    private func adopt(in state: inout State, where orphaned: (ImageGenJob) -> Bool) -> Bool {
        var moved = false
        for index in state.jobs.indices where orphaned(state.jobs[index]) {
            state.jobs[index].owner = Self.mainOwner
            moved = true
            post(.moved(state.jobs[index]), in: state)
        }
        return moved
    }

    /// Everything one surface is waiting for, failures it has not put away included, in the order
    /// it was asked for.
    public func jobs(of owner: String = ImageGenQueue.mainOwner) -> [ImageGenJob] {
        load()
        return locked { $0.jobs.filter { $0.owner == owner } }
    }

    /// Everything on file, whoever asked, failures included.
    public var everything: [ImageGenJob] {
        load()
        return locked { $0.jobs }
    }

    /// Every picture still on its way, whoever asked. One that waits for Cloud to open is not.
    public var out: [ImageGenJob] { everything.filter { $0.isOut && !$0.isPostponed() } }

    /// Those that wait for Cloud to open.
    public var postponed: [ImageGenJob] { everything.filter { $0.isPostponed() } }

    public func job(_ id: String) -> ImageGenJob? {
        load()
        return locked { state in state.jobs.first { $0.id == id } }
    }

    /// The one a notice without a picture is about: the one that failed, else what else of the same
    /// press is still on file.
    public func job(behind arrival: ImageGenArrival) -> ImageGenJob? {
        let pressed = everything.filter { ImageGenArrival.id(of: $0) == arrival.id }
        return pressed.first { $0.id == arrival.failedJob } ?? pressed.first { !$0.isOut } ?? pressed.first
    }

    /// What the machines have been taking, for a line beside a button.
    public var clock: ImageGenClock {
        load()
        return locked { $0.clock }
    }

    /// Asks for one picture for each number, all of the same thing. They join the line at once, and
    /// the machine paints them in this order.
    @discardableResult
    public func ask(
        _ ask: ImageGenAsk, seeds: [UInt64], on endpoint: ImageGenEndpoint,
        owner: String = ImageGenQueue.mainOwner, notBefore: Date? = nil, at moment: Date = Date()
    ) -> [ImageGenJob] {
        load()
        let press = ImageGenJob.mint()
        let jobs = locked { state -> [ImageGenJob] in
            let expected = Self.expected(ask, on: endpoint, in: state)
            let jobs = seeds.enumerated().map { index, seed in
                var job = ImageGenJob(
                    endpoint: endpoint, ask: ask, seed: seed, askedAt: moment,
                    batch: seeds.count > 1
                        ? ImageGenBatch(id: press, index: index, of: seeds.count) : nil,
                    expected: expected, owner: owner)
                job.notBefore = notBefore
                return job
            }
            state.jobs += jobs
            for job in jobs { post(.moved(job), in: state) }
            return jobs
        }
        save()
        send(on: endpoint)
        return jobs
    }

    /// Takes a picture back: off this device at once, and off the machine as soon as it can be told.
    public func stop(_ id: String) {
        remove([id])
    }

    /// Takes back everything one surface is still waiting for.
    public func stopAll(of owner: String? = nil) {
        remove(
            locked { state in
                state.jobs.filter { $0.canStop && (owner == nil || $0.owner == owner) }.map(\.id)
            })
    }

    /// Keeps the app running while a stop travels to the machine, where the system would put it to
    /// sleep as soon as nothing is out.
    ///
    /// - Parameter hold: starts a hold and answers with what ends it.
    public func stayAwake(by hold: @escaping @Sendable () -> @Sendable () -> Void) {
        locked { $0.hold = hold }
    }

    /// Lets go of a failure once it has been read.
    public func putAway(_ id: String) {
        guard let job = job(id), !job.isOut else { return }
        remove([id])
    }

    private func remove(_ ids: [String]) {
        load()
        let wanted = Set(ids)
        takeBack(drop { wanted.contains($0.id) }.filter { $0.attempted && ($0.isOut || !$0.confirmed) })
    }

    private static func isForgotten(_ job: ImageGenJob, at now: Date) -> Bool {
        !job.isOut && now.timeIntervalSince(job.askedAt) > remembered
    }

    /// Lets go of the failures nobody has answered in all this time, for an app that is left open for
    /// weeks and so never reads its notes again.
    func tidy(now: Date = Date()) {
        load()
        drop { Self.isForgotten($0, at: now) }
    }

    /// Takes jobs off this device, and says nothing of it to their machines.
    @discardableResult
    private func drop(where unwanted: (ImageGenJob) -> Bool) -> [ImageGenJob] {
        let gone = locked { state -> [ImageGenJob] in
            let gone = state.jobs.filter(unwanted)
            state.jobs.removeAll { job in gone.contains { $0.id == job.id } }
            for job in gone {
                state.misses[job.id] = nil
                state.settled.remove(job.remoteID)
                state.collectors.removeValue(forKey: job.id)?.task?.cancel()
                post(.removed(job), in: state)
            }
            return gone
        }
        guard !gone.isEmpty else { return [] }
        save()
        for job in gone { hangUp(job.id) }
        return gone
    }

    /// Asks again for a picture that failed. It keeps its tile, which is now the newest.
    ///
    /// One that was sent and never answered may be on the machine after all, so it keeps its name
    /// and is looked for before it is sent. Anything else is a new render under a new name.
    public func retry(_ id: String, at moment: Date = Date()) {
        load()
        let endpoint = locked { state -> ImageGenEndpoint? in
            guard let index = state.jobs.firstIndex(where: { $0.id == id }), !state.jobs[index].isOut
            else { return nil }
            var job = state.jobs[index]
            if job.attempted, !job.confirmed || job.endpoint.isCloud {
                job.phase = .sending
                job.askedAt = moment
                job.progress = nil
                job.refusal = nil
                job.startedAt = nil
            } else {
                job = job.again(at: moment)
            }
            job.expected = Self.expected(job.ask, on: job.endpoint, in: state)
            state.settled.remove(state.jobs[index].remoteID)
            state.jobs[index] = job
            state.misses[id] = nil
            post(.moved(job), in: state)
            return job.endpoint
        }
        guard let endpoint else { return }
        save()
        send(on: endpoint)
    }

    /// Asks again for everything a notice said did not arrive, which is all that failed of what one
    /// press asked for.
    public func retry(arrival id: String) {
        for job in everything where !job.isOut && ImageGenArrival.id(of: job) == id { retry(job.id) }
    }

    /// Goes on from what was written down: at launch, and whenever the app comes back to the front.
    /// Jobs whose own surface did not come back with the app belong to the Studio.
    public func resume() {
        load()
        let machines = locked { state -> [ImageGenEndpoint] in
            state.resting = false
            let present = Set(state.owners.keys).union([Self.mainOwner])
            _ = adopt(in: &state) { !present.contains($0.owner) }
            var seen = Set<String>()
            return state.jobs.filter(\.isOut).map(\.endpoint).filter {
                seen.insert($0.address).inserted
            }
        }
        save()
        for machine in machines {
            bell(machine.address).ring()
            send(on: machine)
            if !machine.isCloud, !machine.isDevice { watch(machine) }
        }
    }

    /// Stops asking without giving anything up, for an app about to be suspended: a socket left open
    /// into a suspension is one the machine goes on writing to.
    public func rest() {
        let (loops, sockets) = locked { state in
            state.resting = true
            let loops = Array(state.senders.values) + Array(state.lookouts.values)
                + Array(state.collectors.values)
            let sockets = Array(state.sockets.values)
            state.senders = [:]
            state.lookouts = [:]
            state.collectors = [:]
            state.sockets = [:]
            return (loops, sockets)
        }
        for loop in loops { loop.task?.cancel() }
        for socket in sockets { socket.task.cancel(with: .goingAway, reason: nil) }
        putDeviceDown()
    }
}

extension ImageGenQueue {
    /// Every client shares one session, so one for each call costs nothing and holds nothing.
    func client(for endpoint: ImageGenEndpoint) -> ImageGenClient {
        ImageGenClient(endpoint: endpoint, session: ImageGenClient.renders)
    }

    func bell(_ machine: String) -> ImageGenBell {
        locked { state in
            if let bell = state.bells[machine] { return bell }
            let bell = ImageGenBell()
            state.bells[machine] = bell
            return bell
        }
    }

    /// Changes one job where it stands and tells whoever is listening. Nothing happens when the job
    /// has gone, or has been asked for afresh since whoever is calling last looked at it.
    @discardableResult
    func change(_ job: ImageGenJob, _ edit: (inout ImageGenJob) -> Void) -> ImageGenJob? {
        var written = false
        let changed = locked { state -> ImageGenJob? in
            guard
                let index = state.jobs.firstIndex(where: {
                    $0.id == job.id && $0.remoteID == job.remoteID
                })
            else { return nil }
            let before = state.jobs[index]
            edit(&state.jobs[index])
            let after = state.jobs[index]
            guard after != before else { return after }
            written = after.differsOnFile(from: before)
            if after.failure != nil, before.failure == nil {
                post(.failed(after), in: state)
            } else if after.phase == before.phase, after.silentSince == before.silentSince,
                after.progress?.stage == before.progress?.stage, before.progress != nil
            {
                post(.progressed(after), in: state)
            } else {
                post(.moved(after), in: state)
            }
            return after
        }
        if written { save() }
        return changed
    }

    /// Puts a job in the place of the one it was, whatever name either has, and writes it down.
    func replace(_ job: ImageGenJob, _ edit: (inout ImageGenJob, State) -> Void) -> Bool {
        let isThere = locked { state -> Bool in
            guard
                let index = state.jobs.firstIndex(where: { $0.id == job.id && $0.remoteID == job.remoteID })
            else { return false }
            var fresh = state.jobs[index]
            edit(&fresh, state)
            state.jobs[index] = fresh
            state.settled.remove(job.remoteID)
            state.misses[job.id] = nil
            state.collectors.removeValue(forKey: job.id)?.task?.cancel()
            post(.moved(fresh), in: state)
            return true
        }
        if isThere { save() }
        return isThere
    }

    func fail(_ job: ImageGenJob, _ reason: String) {
        change(job) {
            $0.phase = .failed(reason)
            $0.progress = nil
            $0.silentSince = nil
        }
        hangUp(job.id)
    }

    /// What one like it has been taking here, else what the cloud says one of its size takes.
    static func expected(_ ask: ImageGenAsk, on endpoint: ImageGenEndpoint, in state: State) -> TimeInterval? {
        state.clock.measured(ask, on: endpoint) ?? ask.cloud.flatMap { state.cloudTimes[$0] }
    }

    /// The end of a job: its picture is written here, its cost is learned, and everybody hears of it
    /// once. Bytes can arrive by two roads at the same moment, and only the first is taken. One that
    /// was stopped while its file was being written is not wanted any more, and neither is the file.
    @discardableResult
    func land(
        _ job: ImageGenJob, data: Data, item: ImageGenLibraryItem?, seconds: Double?, by cloud: CloudPainted? = nil
    ) -> Bool {
        let taken = locked { state -> ImageGenJob? in
            guard
                let held = state.jobs.first(where: {
                    $0.id == job.id && $0.remoteID == job.remoteID
                }), held.isOut, state.landing.insert(job.remoteID).inserted
            else { return nil }
            return held
        }
        guard let taken else { return false }
        defer { locked { _ = $0.landing.remove(job.remoteID) } }
        let vault = vault(cloud != nil ? .cloud : taken.endpoint.isDevice ? .device : .machine)
        let path = if let vault { vault.write(data, prefix: taken.prefix) } else { shelve(data, taken) }
        guard let path else {
            if cloud == nil {
                fail(
                    taken,
                    taken.endpoint.isDevice
                        ? DeviceImageError.noStorage.sentence
                        : ImageGenJobWords.noRoom(machine: taken.endpoint.shortName))
            } else {
                refuse(taken, CloudRefusal(.room))
            }
            return false
        }
        let frame = PictureHead.dimensions(data)
        let recipe = taken.recipe
        let took = seconds ?? Date().timeIntervalSince(taken.startedAt ?? taken.askedAt)
        let picture = ImageGenPicture(
            path: path, prompt: taken.ask.prompt, engine: taken.ask.engine, mode: taken.ask.mode,
            aspect: taken.ask.aspect, size: taken.ask.size, seconds: took, seed: taken.seed,
            steps: cloud != nil ? nil : taken.endpoint.isDevice ? DeviceImageGen.steps : recipe.steps, remoteName: item?.id, width: frame?.width,
            height: frame?.height, ask: taken.ask.placed(as: taken.placed), machine: taken.endpoint.address,
            cloud: cloud.map {
                CloudMade(
                    tile: taken.expectedItem.id, maker: $0.maker, model: $0.model, size: $0.size, counted: $0.counted)
            }, tile: vault == nil ? nil : taken.expectedItem.id)
        vault?.keep(picture)
        let ended = locked { state -> (wanted: Bool, clock: ImageGenClock?) in
            guard state.jobs.contains(where: { $0.id == taken.id && $0.remoteID == taken.remoteID })
            else { return (false, nil) }
            state.jobs.removeAll { $0.id == taken.id }
            state.misses[taken.id] = nil
            state.settled.remove(taken.remoteID)
            var left = 0
            var failed: String?
            if let batch = taken.batch {
                for index in state.jobs.indices where state.jobs[index].batch?.id == batch.id {
                    state.jobs[index].batch?.landed += 1
                    state.jobs[index].batch?.began = batch.began ?? taken.startedAt
                    if state.jobs[index].isOut { left += 1 } else { failed = failed ?? state.jobs[index].id }
                }
            }
            if let seconds { state.clock.learn(taken.ask, on: taken.endpoint, seconds: seconds) }
            post(
                .landed(
                    ImageGenLanding(
                        job: taken, picture: picture, data: data, left: left, failed: failed)),
                in: state)
            if seconds != nil { timeTheRest(in: &state) }
            return (true, seconds == nil ? nil : state.clock)
        }
        guard ended.wanted else {
            if let vault { vault.delete(picture) } else { try? FileManager.default.removeItem(atPath: path) }
            return false
        }
        save()
        if let clock = ended.clock { pen.withLock { ledger.write(clock, on: .clock) } }
        hangUp(taken.id)
        return true
    }

    /// The first of its kind to come says how long the others take, so a press of several of a kind that
    /// machine never painted has a countdown from its second picture on.
    private func timeTheRest(in state: inout State) {
        for index in state.jobs.indices where state.jobs[index].isOut && state.jobs[index].expected == nil {
            let job = state.jobs[index]
            guard let takes = state.clock.measured(job.ask, on: job.endpoint) else { continue }
            state.jobs[index].expected = takes
            post(.moved(state.jobs[index]), in: state)
        }
    }
}

/// A sleep somebody else can cut short: the watcher waits out its turn on it, and a socket that has
/// just heard the picture is done, or a person who has just asked for another, rings it.
final class ImageGenBell: @unchecked Sendable {
    private let lock = NSLock()
    private var sleeper: Task<Void, Never>?
    private var rung = false

    func ring() {
        let sleeping = lock.withLock { () -> Task<Void, Never>? in
            rung = sleeper == nil
            return sleeper
        }
        sleeping?.cancel()
    }

    func wait(_ seconds: TimeInterval) async {
        let sleep = lock.withLock { () -> Task<Void, Never>? in
            guard !rung else {
                rung = false
                return nil
            }
            let sleep = Task<Void, Never> {
                try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            }
            sleeper = sleep
            return sleep
        }
        guard let sleep else { return }
        await withTaskCancellationHandler {
            await sleep.value
        } onCancel: {
            sleep.cancel()
        }
        lock.withLock { sleeper = nil }
    }
}
