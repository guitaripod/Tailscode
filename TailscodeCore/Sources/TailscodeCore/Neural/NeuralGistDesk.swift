import Foundation

/// Who tells turns in short, and when. One desk for the app: a client says which turn it is
/// showing (`want`), reads what is held for it (`reading`), and draws again when `didChange` is
/// posted. Nothing here is on a main thread and nothing waits on one.
///
/// It asks only the model the person filed as theirs, only at an address on this device or their
/// own network, only while the switch is on, and never a model its server would have to load:
/// whether the model is in memory is read from the server first and believed for five minutes. A turn
/// of a chat this computer only watches (``LocalChats``) is told by no model on another machine.
/// One request is out at a time across every turn, the turn asked for last goes first, and a turn
/// is told again no sooner than `NeuralGistPolicy` allows, so a slow model sets its own pace.
///
/// A turn too long for one ask is read a stretch after another with no wait between them, and
/// shows what it showed until the last stretch is told. The stages of each stretch stand from then
/// on, so telling it again reads only what is new.
///
/// What was told is kept in memory for the turns last shown. A long turn's telling is also on file
/// (`NeuralGistShelf`), since it is the one that costs something to make again.
public final class NeuralGistDesk: @unchecked Sendable {
    public static let shared = NeuralGistDesk(shelf: .standard)
    /// Posted when what the desk holds for a turn changed. Its object is a `Change` naming the
    /// turn, so a pane of thirty cards redraws the one that changed and not thirty; no object
    /// means every turn.
    public static let didChange = Notification.Name("tailscode.neuralGist.didChange")

    /// The turn a change is about.
    public final class Change: Sendable {
        public let key: String
        init(_ key: String) { self.key = key }
    }

    /// The key of the turn a posted change is about, nil when it is about all of them. All of them
    /// also means a surface asks again (`want`) for the turn it shows: the model, the switch or the
    /// leave the device has to write may have changed since it last asked.
    public static func changedKey(_ note: Notification) -> String? { (note.object as? Change)?.key }
    public static let heldTurns = 48
    /// How long after a surface last showed a turn its telling may still be asked for.
    public static let fresh: TimeInterval = 120

    public enum Phase: Sendable, Equatable {
        /// Nothing is told: the switch is off, no model is filed, the turn is short, or the model
        /// is not in memory. A surface shows what it showed before there was a telling.
        case none
        /// The first telling is being written.
        case writing
        /// A telling is held; `refreshing` says whether a newer one is being written.
        case told
    }

    public struct Reading: Sendable, Equatable {
        public let phase: Phase
        public let gist: NeuralGist?
        public let writer: String
        public let place: String
        public let refreshing: Bool

        public static let none = Reading(phase: .none, gist: nil, writer: "", place: "", refreshing: false)
    }

    /// A turn as a surface last showed it. The model is held only while a telling of it is still
    /// owed, because a model holds every step of its turn and every line its tools printed:
    /// once the turn is told as it stands, or nobody has shown it for `fresh` seconds, it goes,
    /// and what is left of a turn here is its telling.
    private struct Wanted {
        var model: NeuralBrainModel?
        var answer: String?
        var prompt: String?
        var stepCount: Int
        var running: Bool
        var at: Date
        /// The turn is of a chat that stays on this computer.
        var staysHere = false
    }

    private struct Entry {
        var wanted: Wanted
        var gist: NeuralGist?
        /// The story of a long turn as far as it has been read, while the rest is still to be.
        var story: NeuralGist?
        /// What is on file for the turn is being looked for, and nothing is asked before it is.
        var restoring = false
        /// The turn in short from its own words, shown until a model's telling is held.
        var outline: NeuralGist?
        /// What a client last drew this turn from, and for which state of it.
        var pane: (stamp: String, value: NeuralGistPane?)?
        var inFlight = false
        var asking = false
        /// Who the turn was handed to, which is not always who is filed.
        var asked: (name: String, place: String)?
        /// The telling was put here and no model is asked for another.
        var placed = false
        var failed = false
        /// Whether the turn was running when a surface last brought its prompt and answer; nil
        /// until one has.
        var wordsFor: Bool?
        /// The turn as the outline was last made from it, whether or not it had stages to name:
        /// its steps, whether it ran, and how much of a prompt and an answer there was to read,
        /// since a row is often drawn before its answer is known.
        var outlinedAt: (stepCount: Int, running: Bool, words: Int)?
        var lastAt: Date?

        /// Whether the outline still stands for the turn. A settled turn's does until the turn
        /// changes; a running turn's until it has grown by as much as a telling waits for, so a
        /// turn that adds a step a second is not read whole a second.
        func outlineHolds(stepCount: Int, running: Bool, words: Int) -> Bool {
            guard let at = outlinedAt, at.running == running, at.stepCount <= stepCount, at.words == words else {
                return false
            }
            return running ? stepCount - at.stepCount < NeuralGistPolicy.growth : at.stepCount == stepCount
        }
        var lastTook: TimeInterval?
        var wake: Task<Void, Never>?
    }

    private let lock = NSLock()
    let transport: any NeuralGistTransport
    private let clock: @Sendable () -> Date
    private let helper: @Sendable () -> ImageGenHelper?
    private let isOn: @Sendable () -> Bool
    private let isReady: @Sendable (ImageGenHelper) async -> Bool
    private let duty: DeviceModelDuty
    private let shelf: NeuralGistShelf?
    private var entries: [String: Entry] = [:]
    private var busy = false
    private var spent = Cost()
    private let outliner = DispatchQueue(label: "tailscode.neuralGist.outline", qos: .userInitiated)
    /// The filed model as last found out of memory, or without an answer where the device has a
    /// model to write instead, and when.
    private var asleep: (key: String, at: Date)?
    private var sent = 0
    private var writerMemo: ImageGenHelper??
    private var pinned: Pin?
    private var device: (any NeuralGistDeviceModel)?
    private var deviceRestsUntil: Date?
    /// When Tailscode's own model on this computer may be asked again.
    private var filedRestsUntil: Date?
    private var muted = false
    private var outcome: (@Sendable (String) -> Void)?
    private var settingsObserver: NSObjectProtocol?

    public init(
        transport: any NeuralGistTransport = NeuralGistURLTransport(),
        clock: @escaping @Sendable () -> Date = { Date() },
        helper: @escaping @Sendable () -> ImageGenHelper? = { YourModelStore.current() },
        isOn: @escaping @Sendable () -> Bool = { NeuralGistSetting.isOn },
        isReady: @escaping @Sendable (ImageGenHelper) async -> Bool = NeuralGistDesk.inMemory,
        duty: DeviceModelDuty = .shared, shelf: NeuralGistShelf? = nil
    ) {
        self.duty = duty
        self.shelf = shelf
        self.transport = transport
        self.clock = clock
        self.helper = helper
        self.isOn = isOn
        self.isReady = isReady
        settingsObserver = NotificationCenter.default.addObserver(
            forName: NeuralGistSetting.didChange, object: nil, queue: nil
        ) { [weak self] _ in self?.settingsChanged() }
    }

    deinit {
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
    }

    /// Said once per ask's ending, for a client's diagnostics.
    public var onOutcome: (@Sendable (String) -> Void)? {
        get { lock.withLock { outcome } }
        set { lock.withLock { outcome = newValue } }
    }

    /// How many tellings were asked for, for a check.
    public var requests: Int { lock.withLock { sent } }

    /// The model that would write, when one may: filed, on the person's own network, and the
    /// switch on.
    /// No model is asked and the demo's telling is not set: a check or a bench is running, which
    /// must read the same on every machine. A telling placed by hand still shows.
    public var isMuted: Bool {
        get { lock.withLock { muted } }
        set { lock.withLock { muted = newValue } }
    }

    /// Who a debug launch named to write, whatever the device has filed.
    private enum Pin {
        case helper(ImageGenHelper)
        case device
    }

    /// Who writes a telling: the model the person runs themselves, or the one inside the device.
    public enum Teller: Sendable {
        case yours(ImageGenHelper)
        case device(any NeuralGistDeviceModel)

        public var name: String {
            switch self {
            case .yours(let helper): helper.label ?? helper.model
            case .device(let model): model.name
            }
        }

        public var place: String {
            switch self {
            case .yours(let helper): YourModelWords.inSentence(YourModelWords.machine(of: helper))
            case .device(let model): model.place
            }
        }
    }

    /// Names the writer for this launch whatever the device has filed: a debug launch on a phone
    /// whose own settings must not be written to. A helper that is not on the person's own network
    /// names nobody, so a launch can ask for outlines alone. Nil gives the choice back to the
    /// settings.
    public func pinWriter(_ helper: ImageGenHelper?) {
        lock.withLock {
            pinned = helper.map { .helper($0) }
            writerMemo = nil
        }
        forgetAll()
    }

    /// Has the device's own model write for this launch, whether or not a model is filed or the
    /// switch is on: how a telling on the device is priced.
    public func pinDevice() {
        lock.withLock {
            pinned = .device
            writerMemo = nil
        }
        forgetAll()
    }

    /// Hands the desk the model inside the device, which writes when the person filed none of
    /// their own or theirs is not in memory. Nil on a platform that has none.
    public func useDevice(_ model: (any NeuralGistDeviceModel)?) {
        lock.withLock { device = model }
        forgetAll()
    }

    /// The model inside the device, where it has one that can answer and no debug launch named
    /// another writer.
    public var deviceModel: (any NeuralGistDeviceModel)? {
        let (pin, device) = lock.withLock { (pinned, self.device) }
        if case .helper = pin { return nil }
        return device?.isAvailable == true ? device : nil
    }

    /// How the model inside the device stands, nil on a device whose system has no way to be asked.
    public var builtIn: BuiltInModel? { lock.withLock { device }?.standing }

    /// Who would write now: the device's own model where it has one that can answer, unless the
    /// person picked another by hand (`DeviceLead`), then the filed one, and nobody while the switch
    /// is off. Whether the device may work this moment (in front, not hot) is asked only when a telling
    /// is due, so a telling already held stays shown while the device rests.
    public var teller: Teller? { teller(staysHere: false) }

    private func teller(staysHere: Bool) -> Teller? {
        if isMuted { return nil }
        let filed = writer(staysHere: staysHere)
        if let device = standIn, DeviceLead.leads(over: filed) { return .device(device) }
        return filed.map(Teller.yours)
    }

    /// The person's own model, when one is filed, on their own network, and the switch is on.
    public var writer: ImageGenHelper? {
        if isMuted { return nil }
        switch lock.withLock({ pinned }) {
        case .helper(let pinned): return YourModelStore.isPrivate(pinned) ? pinned : nil
        case .device: return nil
        case nil: break
        }
        if let held = lock.withLock({ writerMemo }) { return held }
        var found: ImageGenHelper?
        if isOn(), let helper = helper(), YourModelStore.isPrivate(helper) { found = helper }
        lock.withLock { writerMemo = .some(found) }
        return found
    }

    /// The same, for a turn whose chat stays on this computer: a model that runs on another machine is
    /// not shown it.
    func writer(staysHere: Bool) -> ImageGenHelper? {
        writer.flatMap { YourModelStore.mayRead($0, staysHere: staysHere) ? $0 : nil }
    }

    /// The model or the switch may have changed: the next look reads them again. A telling by a
    /// model that is no longer the one that writes is dropped with it.
    public func settingsChanged() {
        let before = lock.withLock { () -> ImageGenHelper?? in
            defer { writerMemo = nil }
            return writerMemo
        }
        let after = writer
        guard let before, first(of: before) != first(of: after) else { return }
        outliner.async { [shelf] in shelf?.clear() }
        forgetAll()
    }

    /// Who writes first with this model filed, as one word to compare by.
    private func first(of filed: ImageGenHelper?) -> String? {
        if let device = standIn, DeviceLead.leads(over: filed) { return device.name }
        return filed?.identity
    }

    public func reading(for key: String) -> Reading {
        let placed = lock.withLock { () -> NeuralGist? in
            guard let entry = entries[key], entry.placed else { return nil }
            return entry.gist
        }
        if let placed {
            return Reading(phase: .told, gist: placed, writer: placed.writer, place: placed.place, refreshing: false)
        }
        guard !isMuted, let entry = lock.withLock({ entries[key] }) else { return .none }
        if let gist = entry.gist, teller != nil {
            return Reading(phase: .told, gist: gist, writer: gist.writer, place: gist.place, refreshing: entry.inFlight)
        }
        if let outline = entry.outline {
            return Reading(phase: .told, gist: outline, writer: "", place: "", refreshing: entry.asking)
        }
        guard entry.asking, teller != nil, let asked = entry.asked else { return .none }
        return Reading(phase: .writing, gist: nil, writer: asked.name, place: asked.place, refreshing: true)
    }

    /// What a client draws for a turn, read from the turn once for each state of it. A surface
    /// asks on every refresh, a running turn refreshes with every step, and the pane counts
    /// every step of the turn, so the answer is kept until the turn or its telling changes.
    ///
    /// `most` is how many stages the surface has rows for, nil where it makes room for all of them.
    public func pane(for key: String, model: NeuralBrainModel, most: Int? = nil) -> NeuralGistPane? {
        let began = DispatchTime.now().uptimeNanoseconds
        defer { note(began) }
        let reading = reading(for: key)
        guard reading.phase != .none else { return nil }
        let told = reading.gist.map { "\($0.writtenAt.timeIntervalSinceReferenceDate)|\($0.stepCount)|\($0.writer)" } ?? ""
        let stamp = "\(reading.phase)|\(told)|\(reading.refreshing)|\(model.accountStamp)|\(model.steps.count)|\(most ?? 0)"
        if let held = lock.withLock({ entries[key]?.pane }), held.stamp == stamp { return held.value }
        let made = NeuralGistPane.make(reading: reading, model: model, most: most)
        lock.withLock { entries[key]?.pane = (stamp, made) }
        return made
    }

    /// What a closed card says of a turn in short, with whether a model wrote it. A model's
    /// telling gives its title and its sentence. An outline's title is the prompt and its
    /// sentence is how the answer opens, and a card in a chat sits between exactly those, so an
    /// outline gives the card what the chat folded away instead: what the agent said at each
    /// stage, in order. Nothing is counted, so a card asks for nothing but two strings.
    public func line(for key: String) -> NeuralGistLine? {
        let began = DispatchTime.now().uptimeNanoseconds
        defer { note(began) }
        let reading = reading(for: key)
        guard reading.phase == .told, let gist = reading.gist else { return nil }
        let sentence = gist.isModelWritten ? gist.now : NeuralGistLine.journey(gist.stages)
        guard !sentence.isEmpty else { return nil }
        return NeuralGistLine(title: gist.title, sentence: sentence, isModelWritten: gist.isModelWritten)
    }

    /// A surface is showing this turn and would show it told in short. Cheap enough to call each
    /// time the turn changes: it notes the turn as it stands and asks the model only when the
    /// policy says a telling is due.
    ///
    /// A surface that knows what the turn was asked and how it answered says so with
    /// `bringsWords`; one that does not (a closed card, for which finding them means reading the
    /// conversation) keeps the ones the desk was last given, and asks `lacksWords` first.
    ///
    /// `staysHere` says the chat is one this computer only watches, which was promised to stay on it.
    public func want(
        key: String, model: NeuralBrainModel, answer given: String? = nil, prompt asked: String? = nil,
        bringsWords: Bool = false, staysHere: Bool = false
    ) {
        let began = DispatchTime.now().uptimeNanoseconds
        defer { note(began) }
        let stepCount = model.steps.count
        let now = clock()
        let kept = bringsWords || given != nil || asked != nil
            ? nil : lock.withLock { entries[key].map { ($0.wanted.answer, $0.wanted.prompt) } }
        let answer = kept?.0 ?? given
        let prompt = kept?.1 ?? asked
        guard !isMuted, NeuralGistPolicy.worthTelling(stepCount: stepCount) else {
            lock.withLock { shed(now) }
            return
        }
        let running = model.turn.outcome == .running
        let words = (answer?.utf8.count ?? 0) &* 31 &+ (prompt?.utf8.count ?? 0)
        let state = lock.withLock { () -> (told: Bool, placed: Bool, outlined: Bool) in
            shed(now)
            guard let entry = entries[key] else { return (false, false, false) }
            entries[key]?.wanted.at = now
            entries[key]?.wanted.staysHere = staysHere
            let told = entry.gist.map { $0.stepCount == stepCount && $0.running == running } ?? false
            return (told, entry.placed, entry.outlineHolds(stepCount: stepCount, running: running, words: words))
        }
        if state.placed { return }
        let asks = !state.told && teller(staysHere: staysHere) != nil
        var outline: NeuralGist??
        var outlineLater = false
        if !state.outlined {
            lock.withLock { spent.outlines += 1 }
            if let account = model.accountIfRead(answer: answer, prompt: prompt) {
                outline = .some(
                    NeuralGistOutline.make(
                        account: account, stepCount: stepCount, running: running, prompt: prompt, answer: answer,
                        at: now))
            } else {
                outlineLater = true
            }
        }
        guard asks || outline != nil || outlineLater else {
            if bringsWords { lock.withLock { entries[key]?.wordsFor = running } }
            return
        }
        let wanted = Wanted(
            model: asks ? model : nil, answer: answer, prompt: prompt, stepCount: stepCount, running: running,
            at: now, staysHere: staysHere)
        let restores = lock.withLock { () -> Bool in
            let isNew = entries[key] == nil
            let restores = isNew && shelf != nil && pinned == nil && NeuralGistPolicy.worthKeeping(stepCount: stepCount)
            if isNew {
                entries[key] = Entry(wanted: wanted)
                entries[key]?.restoring = restores
                evict()
            } else {
                entries[key]?.wanted = wanted
                if let read = entries[key]?.story, read.stepCount > stepCount { entries[key]?.story = nil }
                if let told = entries[key]?.gist, told.stepCount > stepCount {
                    entries[key]?.gist = nil
                    entries[key]?.failed = false
                    entries[key]?.lastAt = nil
                }
            }
            if bringsWords { entries[key]?.wordsFor = running }
            if let outline {
                entries[key]?.outline = outline
                entries[key]?.outlinedAt = (stepCount, running, words)
            } else if outlineLater {
                entries[key]?.outlinedAt = (stepCount, running, words)
            }
            return restores
        }
        if restores { restore(key, model: model) }
        if outlineLater {
            readOutline(
                key, model: model, answer: answer, prompt: prompt, stepCount: stepCount, running: running, words: words)
        }
        if asks { consider(key) }
    }

    /// Reads a turn for its outline away from the thread that asked. A card that scrolls into
    /// view has never had its turn's account read, and reading one walks every step and every
    /// line its tools printed: milliseconds for a short turn on an old phone and far more for a
    /// long one, on the thread that is scrolling. Whoever shows the turn hears when it is there.
    private func readOutline(
        _ key: String, model: NeuralBrainModel, answer: String?, prompt: String?, stepCount: Int, running: Bool,
        words: Int
    ) {
        outliner.async { [self] in
            let made = NeuralGistOutline.make(
                account: model.account(answer: answer, prompt: prompt), stepCount: stepCount, running: running,
                prompt: prompt, answer: answer, at: clock())
            let landed = lock.withLock { () -> Bool in
                guard let at = entries[key]?.outlinedAt, at.stepCount == stepCount, at.running == running,
                    at.words == words
                else { return false }
                entries[key]?.outline = made
                entries[key]?.pane = nil
                return true
            }
            if landed { StoreNotice.post(Self.didChange, object: Change(key)) }
        }
    }

    /// Looks for the turn's telling on file, away from the thread that asked, and has it told from
    /// there. A story read only part of the way goes on where it stopped.
    private func restore(_ key: String, model: NeuralBrainModel) {
        outliner.async { [self] in
            let kept = shelf?.telling(for: key, steps: model.steps)
            let landed = lock.withLock { () -> Bool in
                entries[key]?.restoring = false
                guard let kept, let entry = entries[key], entry.gist == nil, entry.story == nil else { return false }
                if kept.isPartial { entries[key]?.story = kept } else { entries[key]?.gist = kept }
                return !kept.isPartial
            }
            if landed { StoreNotice.post(Self.didChange, object: Change(key)) }
            consider(key)
        }
    }

    /// What saying turns in short has cost the thread that asked: every call a surface made to
    /// `want`, `pane` and `line`, the time they took together, the slowest one, and how many
    /// times a turn was read whole for an outline. A surface asks on every refresh, so this is
    /// what a bench reads to know the asking stays free.
    public struct Cost: Sendable, Equatable {
        public var calls = 0
        public var nanoseconds: UInt64 = 0
        public var worst: UInt64 = 0
        public var outlines = 0

        public init() {}
    }

    public var cost: Cost { lock.withLock { spent } }

    private func note(_ began: UInt64) {
        let took = DispatchTime.now().uptimeNanoseconds &- began
        lock.withLock {
            spent.calls += 1
            spent.nanoseconds &+= took
            spent.worst = max(spent.worst, took)
        }
    }

    /// Whether the desk has yet to be told what this turn was asked and how it answered, as the
    /// turn stands: true until a surface has brought them, and again when the turn ends, which
    /// is when it has an answer.
    public func lacksWords(for key: String, model: NeuralBrainModel) -> Bool {
        guard !isMuted, NeuralGistPolicy.worthTelling(stepCount: model.steps.count) else { return false }
        let running = model.turn.outcome == .running
        return lock.withLock {
            guard let entry = entries[key], !entry.placed else { return entries[key] == nil }
            return entry.wordsFor != running
        }
    }

    /// Puts a telling in that no model here wrote: the demo world's, where no server answers, and
    /// a check's, which must read the same on every run. It is shown as it is and never told again.
    public func place(_ gist: NeuralGist, for key: String, model: NeuralBrainModel) {
        let wanted = Wanted(
            model: nil, answer: nil, prompt: nil, stepCount: model.steps.count,
            running: model.turn.outcome == .running, at: clock())
        lock.withLock {
            entries[key]?.wake?.cancel()
            var entry = Entry(wanted: wanted)
            entry.gist = gist
            entry.placed = true
            entries[key] = entry
            evict()
        }
        StoreNotice.post(Self.didChange, object: Change(key))
    }

    /// Takes one turn's telling away, placed or written.
    public func forget(_ key: String) {
        let wake = lock.withLock { entries.removeValue(forKey: key)?.wake }
        wake?.cancel()
        StoreNotice.post(Self.didChange, object: Change(key))
    }

    /// Forgets everything told, so the next look asks again: the model or the switch changed.
    public func forgetAll() {
        let wakes = lock.withLock { () -> [Task<Void, Never>] in
            let held = entries.values.compactMap(\.wake)
            entries.removeAll()
            asleep = nil
            return held
        }
        for wake in wakes { wake.cancel() }
        StoreNotice.post(Self.didChange)
    }

    /// Whether the filed model is one its server holds in memory, or serves without loading:
    /// the same reading the Your model page shows, for the one door the model is behind.
    public static let inMemory: @Sendable (ImageGenHelper) async -> Bool = { helper in
        guard let parts = URLComponents(string: helper.address), let host = parts.host else { return false }
        #if os(Linux)
            if OwnModel.isHere(helper) {
                guard OwnModelLeave.mayWork else { return false }
                OwnModelDesk.shared.used()
            }
        #endif
        let port = parts.port ?? (parts.scheme == "https" ? 443 : 80)
        let server = await YourModelSurvey.server(
            host: host, port: port, machine: YourModelSurvey.machineName(host), session: .shared)
        guard let server, let found = YourModelPick.find(helper, in: [server]) else { return false }
        return YourModelPick.asksOnItsOwn(found)
    }

    /// When a telling that is due may start. The filed model may whenever it is not known to be out
    /// of memory, which is also what keeps a turn from waiting on a device that rests. The device's own
    /// may while the device lets it work (the app in front, not hot); where neither may, the turn waits
    /// to be shown again, which a surface does when the device says it may (`didChange` naming no turn),
    /// and is never held as failed. While Clean has the device's model the turn is looked at again once
    /// it is let go.
    private enum Leave {
        case now
        case after(TimeInterval)
        case held
    }

    private func leave(staysHere: Bool) -> Leave {
        if let writer = writer(staysHere: staysHere), !isKnownAsleep(writer) {
            let rest = filedRest(writer)
            return rest > 0 ? .after(rest) : .now
        }
        guard let device = standIn, device.mayTell else { return .held }
        guard let wait = duty.wait(clock(), needsRest: device.needsRest) else { return .now }
        return .after(wait)
    }

    /// How long the filed model still rests, which only Tailscode's own on this computer does.
    func filedRest(_ helper: ImageGenHelper) -> TimeInterval {
        guard OwnModel.isHere(helper), let until = lock.withLock({ filedRestsUntil }) else { return 0 }
        return max(0, until.timeIntervalSince(clock()))
    }

    /// The device's own model, where it writes for this launch: there is one that can answer, no
    /// other writer is pinned, and the switch is on.
    var standIn: (any NeuralGistDeviceModel)? {
        let (pin, device) = lock.withLock { (pinned, self.device) }
        guard let device, device.isAvailable, !isMuted else { return nil }
        switch pin {
        case .helper: return nil
        case .device: return device
        case nil: return isOn() ? device : nil
        }
    }

    /// Whether a debug launch named its own writer: a bench or a check, which leaves nothing on file.
    var isPinned: Bool { lock.withLock { pinned != nil } }

    /// Whether a telling is being written now, by either model.
    public var isBusy: Bool { lock.withLock { busy } }

    /// This computer's own chats came on show. Whose a turn is was settled when it was last shown, so nobody is
    /// asked about one until it is shown again, and one that is being read goes on with no model elsewhere.
    func keepAllHere() {
        lock.withLock {
            for (key, entry) in entries {
                entries[key]?.wanted.staysHere = true
                if !entry.inFlight { entries[key]?.wanted.model = nil }
            }
        }
        StoreNotice.post(Self.didChange)
    }

    private func staysHere(_ key: String) -> Bool { lock.withLock { entries[key]?.wanted.staysHere == true } }

    /// Lets go of every model nobody has shown for `fresh` seconds. Called with the lock held.
    private func shed(_ now: Date) {
        for (key, entry) in entries where entry.wanted.model != nil && !entry.inFlight {
            if now.timeIntervalSince(entry.wanted.at) > Self.fresh { entries[key]?.wanted.model = nil }
        }
    }

    /// Lets go of every turn's model at once: the system asked for memory back. A telling still
    /// owed is asked for again the next time its turn is shown.
    public func relieve() {
        lock.withLock {
            for (key, entry) in entries where !entry.inFlight { entries[key]?.wanted.model = nil }
        }
    }

    /// How many turns' models are held, for a check.
    public var heldModels: Int { lock.withLock { entries.values.filter { $0.wanted.model != nil }.count } }

    private func evict() {
        guard entries.count > Self.heldTurns else { return }
        let oldest = entries.filter { !$0.value.inFlight }.min { $0.value.wanted.at < $1.value.wanted.at }
        guard let oldest else { return }
        oldest.value.wake?.cancel()
        entries.removeValue(forKey: oldest.key)
    }

    /// Starts a telling when one is due and nothing else is out; when it is only the wait that
    /// is not over, wakes itself once it is.
    private func consider(_ key: String) {
        let now = clock()
        let start = leave(staysHere: staysHere(key))
        enum Verdict {
            case start
            case wake(TimeInterval)
            case nothing
        }
        let verdict = lock.withLock { () -> Verdict in
            guard var entry = entries[key], !entry.inFlight, !entry.restoring else { return .nothing }
            guard entry.wanted.model != nil, now.timeIntervalSince(entry.wanted.at) <= Self.fresh else {
                entries[key]?.wanted.model = nil
                return .nothing
            }
            let since = entry.lastAt.map { now.timeIntervalSince($0) }
            let told = entry.gist.map { (stepCount: $0.stepCount, running: $0.running) }
            let goesOn = entry.story != nil && !entry.failed
            let due = goesOn || NeuralGistPolicy.isDue(
                told: told, stepCount: entry.wanted.stepCount, running: entry.wanted.running,
                sinceLast: since, lastTook: entry.lastTook, failed: entry.failed)
            if due {
                guard !busy else { return .nothing }
                switch start {
                case .now: break
                case .after(let seconds): return entry.wake == nil ? .wake(max(0.5, seconds)) : .nothing
                case .held: return .nothing
                }
                busy = true
                entry.inFlight = true
                entry.wake?.cancel()
                entry.wake = nil
                entries[key] = entry
                return .start
            }
            guard entry.wake == nil, let since else { return .nothing }
            let later = NeuralGistPolicy.isDue(
                told: told, stepCount: entry.wanted.stepCount, running: entry.wanted.running,
                sinceLast: .greatestFiniteMagnitude, lastTook: entry.lastTook, failed: entry.failed)
            guard later else { return .nothing }
            let wait = entry.failed ? NeuralGistPolicy.afterFailure : NeuralGistPolicy.wait(afterTaking: entry.lastTook ?? 0)
            return .wake(max(0.5, wait - since))
        }
        switch verdict {
        case .start:
            Task.detached { [self] in await tell(key) }
        case .wake(let seconds):
            let task = Task.detached { [self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                lock.withLock { entries[key]?.wake = nil }
                consider(key)
            }
            lock.withLock {
                if entries[key] != nil, entries[key]?.wake == nil { entries[key]?.wake = task } else { task.cancel() }
            }
        case .nothing:
            break
        }
    }

    private func tell(_ key: String) async {
        let started = clock()
        let written = await write(key)
        let finished = clock()
        let took = finished.timeIntervalSince(started)
        lock.withLock {
            busy = false
            guard var entry = entries[key] else { return }
            entry.inFlight = false
            entry.asking = false
            switch written {
            case .told(let gist):
                entry.lastAt = finished
                entry.lastTook = took
                entry.failed = false
                if gist.isPartial {
                    entry.story = gist
                    entry.wanted.at = finished
                } else {
                    entry.gist = gist
                    entry.story = nil
                    if gist.stepCount == entry.wanted.stepCount, gist.running == entry.wanted.running {
                        entry.wanted.model = nil
                    }
                }
            case .nothing:
                entry.lastAt = finished
                entry.lastTook = took
                entry.failed = true
            case .held:
                break
            }
            entries[key] = entry
        }
        say(written, took: took)
        StoreNotice.post(Self.didChange, object: Change(key))
        for next in waiting() { consider(next) }
    }

    /// The turns that may be told next, the one shown last first. One that has no telling and has
    /// waited for half as long as it is remembered goes before them: a turn read in ten stretches
    /// is asked for again after each, and the turns beside it on the screen would be let go of
    /// before it was done.
    private func waiting() -> [String] {
        let now = clock()
        func lapses(_ entry: Entry) -> Bool {
            entry.wanted.model != nil && entry.gist == nil && entry.story == nil && !entry.failed
                && now.timeIntervalSince(entry.wanted.at) > Self.fresh / 2
        }
        return lock.withLock {
            entries.filter { !$0.value.inFlight }.sorted { one, other in
                let first = lapses(one.value)
                return first == lapses(other.value) ? one.value.wanted.at > other.value.wanted.at : first
            }.map(\.key)
        }
    }

    /// What came of asking for a telling.
    private enum Written {
        case told(NeuralGist)
        /// A model was asked and wrote nothing that could be read.
        case nothing
        /// No model was asked: the filed one is out of memory and the device may not write now.
        case held

        var isTold: Bool {
            if case .told = self { return true }
            return false
        }

        /// What came of asking a second model after this: its telling, or the most that is known.
        func or(_ next: Written) -> Written {
            if case .held = next { return self }
            return next
        }
    }

    /// The one that leads writes (`DeviceLead`), and the other where it may not or gave no answer. A
    /// server that is there and does not write is then left alone as long as one whose model is out of
    /// memory, so a turn does not wait it out at every telling.
    private func write(_ key: String) async -> Written {
        let steps = lock.withLock { entries[key]?.wanted.model?.steps }
        let filed = writer(staysHere: staysHere(key))
        let deviceFirst = DeviceLead.leads(over: filed) && (filed == nil || deviceIsFree)
        var written = deviceFirst ? await writeOnDevice(key) : .held
        if let filed, !written.isTold {
            written = written.or(await writeOnFiled(key, helper: filed))
        }
        if !deviceFirst, !written.isTold {
            written = written.or(await writeOnDevice(key))
        }
        if case .told(let gist) = written, let steps { shelve(gist, for: key, steps: steps) }
        return written
    }

    /// Whether the device's own model may write this moment without a wait, which it must where a
    /// filed one is there to write instead.
    private var deviceIsFree: Bool {
        guard let device = standIn, device.mayTell else { return false }
        let now = clock()
        guard duty.wait(now, needsRest: device.needsRest) == nil else { return false }
        guard device.needsRest, let until = lock.withLock({ deviceRestsUntil }) else { return true }
        return until <= now
    }

    private func writeOnFiled(_ key: String, helper: ImageGenHelper) async -> Written {
        guard await ready(helper) else { return .held }
        if let gist = await write(key, helper: helper) { return .told(gist) }
        if standIn != nil { lock.withLock { asleep = (helper.identity, clock()) } }
        return .nothing
    }

    /// Says how an ask ended, for a client's diagnostics: who wrote, how much of the turn and in
    /// how long, or that nothing came. Never a word of the turn or of its telling.
    private func say(_ written: Written, took: TimeInterval) {
        guard let note = onOutcome else { return }
        let seconds = String(format: "%.1f", took)
        switch written {
        case .told(let gist):
            let reach = gist.isPartial ? "read to step \(gist.stepCount)" : "told \(gist.stepCount) steps"
            note("in short: \(reach) in \(gist.stages.count) stages by \(gist.writer), \(seconds) s")
        case .nothing: note("in short: no telling came, \(seconds) s")
        case .held: note("in short: waits, no model may write now")
        }
    }

    /// Puts a long turn's telling on file. A launch that names its own writer is a bench or a
    /// check, and leaves nothing behind.
    private func shelve(_ gist: NeuralGist, for key: String, steps: [NeuralStep]) {
        guard let shelf, lock.withLock({ pinned == nil && entries[key] != nil }),
            NeuralGistPolicy.worthKeeping(stepCount: steps.count), steps.indices.contains(gist.stepCount - 1)
        else { return }
        shelf.keep(gist, for: key, lastStep: steps[gist.stepCount - 1].id)
    }

    /// The device's own model writes. It writes only while the device lets it, and a device that
    /// rests does so twice as long as its last telling took before it writes another, so it works at
    /// most a third of the time.
    private func writeOnDevice(_ key: String) async -> Written {
        guard let device = standIn else { return .held }
        if device.needsRest, let restsUntil = lock.withLock({ deviceRestsUntil }) {
            let wait = restsUntil.timeIntervalSince(clock())
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        }
        guard device.mayTell, lock.withLock({ entries[key]?.wanted.model != nil }) else { return .held }
        lock.withLock {
            sent += 1
            entries[key]?.asking = true
            entries[key]?.asked = (device.name, device.place)
        }
        StoreNotice.post(Self.didChange, object: Change(key))
        let started = clock()
        let told = await device.tell { [weak self] budget in self?.ask(for: key, budget: budget, parted: true) }
        let finished = clock()
        let warm = device.isWarm
        lock.withLock {
            deviceRestsUntil = finished.addingTimeInterval(
                NeuralGistDevicePolicy.rest(afterTaking: finished.timeIntervalSince(started), warm: warm))
        }
        guard let told else { return .nothing }
        return told.ask.read(told.text, writer: device.name, place: device.place, at: finished).map(Written.told)
            ?? .nothing
    }

    /// Tailscode's own model works on the computer the person is using, so there it rests as the device's own does
    /// after a telling that took a while, which on graphics none does.
    func restFiled(_ helper: ImageGenHelper, since started: Date) {
        let now = clock()
        let took = now.timeIntervalSince(started)
        guard OwnModel.isHere(helper), took > OwnModel.shortWork else { return }
        lock.withLock { filedRestsUntil = now.addingTimeInterval(NeuralGistDevicePolicy.rest(afterTaking: took)) }
    }

    private func write(_ key: String, helper: ImageGenHelper) async -> NeuralGist? {
        let budget = OwnModel.logBudget(for: helper)
        guard let ask = ask(for: key, budget: budget, helper: helper),
            let url = URL(string: helper.address + "/v1/chat/completions")
        else { return nil }
        let started = clock()
        defer { restFiled(helper, since: started) }
        let teller = Teller.yours(helper)
        lock.withLock {
            sent += 1
            entries[key]?.asking = true
            entries[key]?.asked = (teller.name, teller.place)
        }
        StoreNotice.post(Self.didChange, object: Change(key))
        guard let (answered, data) = await send(ask, key: key, budget: budget, to: url, helper: helper) else { return nil }
        return answered.read(completion: data, writer: teller.name, place: teller.place, at: clock())
    }

    /// The ask sent, and sent again with half the log each time the model's server says its
    /// context is full, down to `NeuralGistAsk.smallestBudget`. Every ask starts whole: a context
    /// shared with other clients is full only for a while, and a server refuses an ask that does
    /// not fit before it spends anything on it. Gives back the ask that was answered with its answer.
    private func send(
        _ first: NeuralGistAsk, key: String, budget: Int, to url: URL, helper: ImageGenHelper
    ) async -> (NeuralGistAsk, Data)? {
        var ask = first
        var budget = budget
        while true {
            do {
                return (ask, try await transport.post(url, body: ask.body(model: helper.model)))
            } catch is NeuralGistTooLong {
                budget /= 2
                guard budget >= NeuralGistAsk.smallestBudget, let shorter = self.ask(for: key, budget: budget, helper: helper)
                else { return nil }
                lock.withLock { sent += 1 }
                ask = shorter
            } catch {
                return nil
            }
        }
    }

    /// What a filed model is asked: the log in parts where it is small, unless the turn has no parts to name.
    private func ask(for key: String, budget: Int, helper: ImageGenHelper) -> NeuralGistAsk? {
        (SmallModel.isGivenParts(helper) ? ask(for: key, budget: budget, parted: true) : nil)
            ?? ask(for: key, budget: budget, parted: false)
    }

    /// What the model is asked for a turn as it was last shown. The turn's model is read here and
    /// let go of before the request is out, so nothing of the transcript is held while a slow
    /// model writes.
    private func ask(for key: String, budget: Int, parted: Bool) -> NeuralGistAsk? {
        let held = lock.withLock { () -> (wanted: Wanted, told: NeuralGist?)? in
            entries[key].map { ($0.wanted, $0.story ?? $0.gist) }
        }
        guard let held, let model = held.wanted.model else { return nil }
        if parted {
            return NeuralGistAsk.makeParted(
                account: model.account(answer: held.wanted.answer, prompt: held.wanted.prompt),
                stepCount: held.wanted.stepCount, running: held.wanted.running, prompt: held.wanted.prompt,
                answer: held.wanted.answer, told: held.told, budget: budget)
        }
        return NeuralGistAsk.make(
            account: model.account(answer: held.wanted.answer, prompt: held.wanted.prompt),
            stepCount: held.wanted.stepCount, running: held.wanted.running, prompt: held.wanted.prompt,
            answer: held.wanted.answer, told: held.told, budget: budget)
    }

    /// Whether the model may be asked now. A model found out of memory is not looked for again for
    /// `readinessHolds`; one found in memory is looked for before every ask, because a model its
    /// server swapped out since would be loaded by the ask itself, stopping whatever took its place.
    func ready(_ helper: ImageGenHelper) async -> Bool {
        if isKnownAsleep(helper) { return false }
        let now = clock()
        let answer = await isReady(helper)
        lock.withLock { asleep = answer ? nil : (helper.identity, now) }
        return answer
    }

    /// Whether the model was found out of memory, or without an answer, so lately that its server
    /// is not asked again.
    func isKnownAsleep(_ helper: ImageGenHelper) -> Bool {
        let now = clock()
        return lock.withLock {
            guard let asleep, asleep.key == helper.identity else { return false }
            return now.timeIntervalSince(asleep.at) < NeuralGistPolicy.readinessHolds
        }
    }
}
