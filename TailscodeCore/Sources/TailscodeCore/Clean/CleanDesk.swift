import Foundation

/// The model inside the device tidying a reply: the seam `TailscodeOnDevice` fills with Apple
/// Intelligence where it can, and a check fills with an answer of its own.
public protocol CleanDeviceModel: Sendable {
    var name: String { get }
    var place: String { get }
    var isAvailable: Bool { get }
    /// Available, the app in front, the device neither hot nor saving power.
    var mayTell: Bool { get }
    var isWarm: Bool { get }
    func clean(_ ask: CleanAsk) async -> CleanAnswer?
}

/// When the device's own model was last put to work by Clean, so Ironwit's In short, which runs
/// on the same model, waits its turn: together they keep the device's model to the share
/// `NeuralGistDevicePolicy` allows one of them.
public final class DeviceModelDuty: @unchecked Sendable {
    /// The one duty every desk on the device shares; a check makes its own.
    public static let shared = DeviceModelDuty()
    private let lock = NSLock()
    private var until: Date?
    private var working = false

    public init() {}

    func begin() -> Bool {
        lock.withLock {
            guard !working else { return false }
            working = true
            return true
        }
    }

    func end(restingUntil date: Date) {
        lock.withLock {
            working = false
            until = date
        }
    }

    var restsUntil: Date? { lock.withLock { until } }

    /// How long until the model may be taken up by a telling: nil when it may be now. One that is
    /// at work is looked for again shortly; its rest is waited out only by a device that rests.
    func wait(_ now: Date, needsRest: Bool) -> TimeInterval? {
        lock.withLock {
            if working { return Self.whileWorking }
            guard needsRest, let until, now < until else { return nil }
            return until.timeIntervalSince(now)
        }
    }

    private static let whileWorking: TimeInterval = 1
}

/// A reply as a person reads it at one stop.
public struct CleanResult: Sendable, Equatable, Codable {
    public let text: String
    public let decisions: [CleanDecision]
    public let wordsBefore: Int
    public let wordsAfter: Int
    /// The model that tidied it; nil when the rules did.
    public let writer: String?
    public let place: String?
}

/// Tidies replies. The rules answer at once, on the thread that asks, and are kept; a model's
/// version is asked for only for replies a client marks as worth it, one at a time, the newest
/// first, and lands later with a change notice. The device's own model is asked first unless another was
/// picked by hand (`DeviceLead`), only while the app is in front, cool and not saving power, resting
/// twice as long as its last tidying took; the filed one only at an address on the person's own network
/// and only while its server holds it in memory. A
/// reply of a chat this computer only watches (``LocalChats``) is sent to no model on another machine.
/// An accepted model version is written to `CleanCache` beside the app's other durable state so a
/// later launch draws it at once without asking again; rejected answers are never kept.
public final class CleanDesk: @unchecked Sendable {
    public static let shared = CleanDesk()
    public static let heldReplies = 600
    /// The longest a model may take for one reply before the rules' version stands.
    public static let longest: TimeInterval = 45
    /// How many attempts one reply gets: an ask that could not start is taken up again on a later
    /// show, never in the same breath, and never past this.
    public static let maxTries = 3

    public enum Teller: Sendable {
        case yours(ImageGenHelper)
        case device(any CleanDeviceModel)
    }

    private struct Entry {
        var rules: CleanResult
        var model: CleanResult?
        var modelKey: String? = nil
        var doneKey: String? = nil
        var source: String
        var level: CleanLevel
        var recipe: CleanRecipe
        var wanted: Date
        var eligible: Bool
        /// The reply is of a chat that stays on this computer.
        var staysHere = false
        var asking = false
        /// Attempts made, and when the last one ended, so a retry waits its rest and stops at `maxTries`.
        var tries = 0
        var lastTried: Date? = nil
    }

    /// How one ask ended. Accepted versions are cached and drawn. Failed ones — the model's words
    /// thrown away, or nothing a model could do better — end the reply's asking. Unavailable ones
    /// sent nothing (the model was not ready, not allowed, or answered nothing) and are asked again
    /// on a later show, after `NeuralGistPolicy.readinessHolds`.
    private enum Outcome {
        case accepted(CleanResult, modelKey: String)
        case failed(String)
        case unavailable(String)
    }

    private struct ModelState {
        let keys: Set<String>
        let preferred: String?
        let available: Bool
    }

    /// What tidying has cost, for a bench and a check.
    public struct Cost: Sendable, Equatable {
        public var rules = 0
        public var rulesNanoseconds: UInt64 = 0
        public var asks = 0
        public var accepted = 0
        public var rejected: [String: Int] = [:]
        public var modelSeconds: Double = 0
        public var promptTokens = 0
        public var answerTokens = 0

        public init() {}
    }

    private let lock = NSLock()
    private let transport: any NeuralGistTransport
    private let clock: @Sendable () -> Date
    private let helper: @Sendable () -> ImageGenHelper?
    private let isReady: @Sendable (ImageGenHelper) async -> Bool
    private let duty: DeviceModelDuty
    private let cache: CleanCache
    private var entries: [String: Entry] = [:]
    private var liveKeys: [String: Date] = [:]
    private var heldSince: [String: Date] = [:]
    private static let liveWindow: TimeInterval = 30 * 60
    private var busy = false
    /// Looks again once the device's own model has rested.
    private var wake: Task<Void, Never>?
    private var device: (any CleanDeviceModel)?
    private var muted = false
    private var spent = Cost()
    private var readiness: (key: String, ready: Bool, at: Date)?

    public init(
        transport: any NeuralGistTransport = NeuralGistURLTransport(),
        clock: @escaping @Sendable () -> Date = { Date() },
        helper: @escaping @Sendable () -> ImageGenHelper? = { YourModelStore.current() },
        isReady: @escaping @Sendable (ImageGenHelper) async -> Bool = NeuralGistDesk.inMemory,
        duty: DeviceModelDuty = .shared,
        cache: CleanCache = .shared
    ) {
        self.transport = transport
        self.clock = clock
        self.helper = helper
        self.isReady = isReady
        self.duty = duty
        self.cache = cache
    }

    /// No model is asked: a check or a bench reads the rules alone.
    public var isMuted: Bool {
        get { lock.withLock { muted } }
        set { lock.withLock { muted = newValue } }
    }

    /// Said once per ask's ending, for a client's diagnostics: who accepted, why a rewrite was
    /// thrown away, or why no ask went out, with the reply's key.
    public var onOutcome: (@Sendable (String) -> Void)?

    public var cost: Cost { lock.withLock { spent } }

    public func resetCost() { lock.withLock { spent = Cost() } }

    public func useDevice(_ model: (any CleanDeviceModel)?) {
        let changed = lock.withLock {
            let before = device.map(Self.deviceKey)
            device = model
            return before != model.map(Self.deviceKey)
        }
        if changed { CleanState.bump() }
    }

    /// Who would tidy now with a model: the device's own where it has one, unless another was picked
    /// by hand (`DeviceLead`), then the one filed on the person's network, and nobody when the person
    /// chose the rules alone. Of the filed ones only one that runs here reads a chat that stays on this
    /// computer (`staysHere`).
    public func teller(for recipe: CleanRecipe, staysHere: Bool = false) -> Teller? {
        guard !isMuted, recipe.modelTidies else { return nil }
        let filed = filed(staysHere: staysHere)
        if let device = readyDevice, DeviceLead.leads(over: filed) { return .device(device) }
        return filed.map(Teller.yours)
    }

    /// The filed model, where it may read a reply of such a chat.
    private func filed(staysHere: Bool) -> ImageGenHelper? {
        helper().flatMap { YourModelStore.mayRead($0, staysHere: staysHere) ? $0 : nil }
    }

    private var readyDevice: (any CleanDeviceModel)? {
        lock.withLock { device }.flatMap { $0.isAvailable ? $0 : nil }
    }

    /// The reply at a stop. Answers from what is held, the cache or the rules, never waiting; when
    /// `eligible`, a model's version is asked for if one may write and none is held. `writing` is
    /// whether a model's version is still owed: being written, or waiting its turn.
    public func result(
        key: String, text: String, level: CleanLevel, recipe: CleanRecipe, eligible: Bool, staysHere: Bool = false
    ) -> (result: CleanResult, writing: Bool) {
        let id = Self.id(key: key, text: text, level: level, recipe: recipe)
        let now = clock()
        let model = modelState(for: recipe, staysHere: staysHere)
        var held = lock.withLock { () -> Entry? in
            guard var entry = entries[id] else { return nil }
            entry.wanted = now
            entry.eligible = entry.eligible || eligible
            entry.staysHere = staysHere
            entries[id] = entry
            return entry
        }
        if held == nil {
            let cached = cache.lookup(id: id)
            let began = DispatchTime.now().uptimeNanoseconds
            let rules = Self.rules(text, level: level, recipe: recipe)
            let took = DispatchTime.now().uptimeNanoseconds &- began
            let valid = cached.flatMap { entry in
                model.keys.contains(entry.modelKey) ? entry : nil
            }
            held = lock.withLock { () -> Entry in
                if let existing = entries[id] {
                    var entry = existing
                    entry.wanted = now
                    entry.eligible = entry.eligible || eligible
                    entry.staysHere = staysHere
                    entries[id] = entry
                    return entry
                }
                spent.rules += 1
                spent.rulesNanoseconds &+= took
                let entry = Entry(
                    rules: rules, model: valid?.model, modelKey: valid?.modelKey,
                    doneKey: valid?.modelKey, source: text, level: level, recipe: recipe, wanted: now,
                    eligible: eligible, staysHere: staysHere)
                entries[id] = entry
                evict()
                return entry
            }
        }
        guard let entry = held else { return (Self.rules(text, level: level, recipe: recipe), false) }
        if let cleaned = validModel(entry, in: model) {
            return (cleaned, false)
        }
        if eligible { consider() }
        return (entry.rules, owed(id, model: model))
    }

    /// Remembers that a reply was drawn while it was still being written, so the model's version
    /// owed when it settles is held until it lands rather than the rules' version being read
    /// twice. A chat opened onto a finished reply was never streamed here, so it draws the rules'
    /// cached version at once and the model is never asked.
    /// Says when the reply was first drawn live, which is when its hold began.
    @discardableResult
    public func noteLive(key: String) -> Date {
        let now = clock()
        return lock.withLock {
            liveKeys[key] = now
            let since = heldSince[key] ?? now
            heldSince[key] = since
            if liveKeys.count > Self.heldReplies {
                liveKeys = liveKeys.filter { now.timeIntervalSince($0.value) < Self.liveWindow }
                heldSince = heldSince.filter { liveKeys[$0.key] != nil }
            }
            return since
        }
    }

    /// When the reply was first drawn live here, nil when it never was.
    public func liveSince(key: String) -> Date? {
        lock.withLock { liveKeys[key] == nil ? nil : heldSince[key] }
    }

    /// Whether `key` was written onto a screen here this session.
    public func wasLive(key: String) -> Bool {
        let now = clock()
        return lock.withLock {
            guard let at = liveKeys[key] else { return false }
            guard now.timeIntervalSince(at) < Self.liveWindow else {
                liveKeys[key] = nil
                heldSince[key] = nil
                return false
            }
            return true
        }
    }

    /// Whether a model's version of a reply is being written or will be once the one out lands. A
    /// reply whose first attempt has already ended is not held: the rules' version stands under its
    /// reader while a retry waits its rest, and replaces it when the retry lands.
    private func owed(_ id: String, model: ModelState) -> Bool {
        guard let entry = lock.withLock({ entries[id] }), entry.eligible else { return false }
        guard let preferred = model.preferred, model.available else { return false }
        return entry.asking || (entry.doneKey != preferred && entry.tries == 0)
    }

    private func validModel(_ entry: Entry, in model: ModelState) -> CleanResult? {
        guard entry.recipe.modelTidies, let key = entry.modelKey, model.keys.contains(key) else {
            return nil
        }
        return entry.model
    }

    private static func yoursKey(_ helper: ImageGenHelper) -> String {
        "yours|\(helper.identity)"
    }

    private static func deviceKey(_ model: any CleanDeviceModel) -> String {
        "device|\(model.name)|\(model.place)"
    }

    /// Whose version of a reply may be shown, and who would write one now.
    private func modelState(for recipe: CleanRecipe, staysHere: Bool) -> ModelState {
        guard !isMuted, recipe.modelTidies else { return ModelState(keys: [], preferred: nil, available: false) }
        var keys: Set<String> = []
        if let helper = helper(), YourModelStore.isPrivate(helper) { keys.insert(Self.yoursKey(helper)) }
        let device = lock.withLock { device }
        if let device { keys.insert(Self.deviceKey(device)) }
        switch teller(for: recipe, staysHere: staysHere) {
        case .yours(let helper)?: return ModelState(keys: keys, preferred: Self.yoursKey(helper), available: true)
        case .device(let model)?: return ModelState(keys: keys, preferred: Self.deviceKey(model), available: true)
        case nil: return ModelState(keys: keys, preferred: device.map(Self.deviceKey), available: false)
        }
    }

    static func id(key: String, text: String, level: CleanLevel, recipe: CleanRecipe) -> String {
        let language = Localized.language ?? ""
        return "\(key)|\(level.rawValue)|\(recipe.stamp)|\(language)|\(text.utf8.count)|\(CleanDigest.hex(of: text))"
    }

    /// The reply tidied by the rules alone.
    public static func rules(_ text: String, level: CleanLevel, recipe: CleanRecipe) -> CleanResult {
        let blocks = CleanText.blocks(text)
        let before = CleanText.proseWords(blocks)
        var prose = blocks
        var decisions: [CleanDecision] = []
        if level.asksWithButtons { (decisions, prose) = CleanDecisions.read(blocks) }
        let cleaned: [CleanBlock]
        if level == .edited {
            cleaned = CleanRules.edited(prose, isNarration: false)
        } else if level.rewrites {
            cleaned = CleanCheck.restoring(
                keeps: recipe.keeps,
                into: CleanRules.shortened(prose, level: level, keeps: recipe.keeps, focus: decisions.map(\.question)),
                from: prose, level: level)
        } else {
            cleaned = prose
        }
        return assemble(cleaned, from: prose, level: level, recipe: recipe, decisions: decisions, before: before)
    }

    /// The prose a stop kept, with code and tables carried the way the person asked: in place at
    /// Edited, after the words at a stop that rewrites, and only when kept.
    static func assemble(
        _ prose: [CleanBlock], from source: [CleanBlock], level: CleanLevel, recipe: CleanRecipe,
        decisions: [CleanDecision], before: Int, writer: String? = nil, place: String? = nil
    ) -> CleanResult {
        var blocks = prose
        if level.rewrites, recipe.keeps.contains(.code) { blocks += source.filter(\.isVerbatim) }
        let after = CleanText.proseWords(blocks) + decisions.reduce(0) { $0 + CleanText.words($1.question) }
        return CleanResult(
            text: CleanText.markdown(blocks), decisions: decisions, wordsBefore: before, wordsAfter: after,
            writer: writer, place: place)
    }

    /// This computer's own chats came on show. Whose a reply is was settled when it was last drawn, so no model
    /// is asked about one until it is drawn again.
    func keepAllHere() {
        CleanPreviewSource.forget()
        lock.withLock {
            for key in entries.keys { entries[key]?.eligible = false }
        }
        CleanState.bump()
    }

    /// Forgets everything tidied: the person's model changed.
    public func forgetAll() {
        lock.withLock {
            entries.removeAll()
            liveKeys.removeAll()
            heldSince.removeAll()
            readiness = nil
        }
        cache.clear()
        CleanState.bump()
    }

    private func evict() {
        while entries.count > Self.heldReplies,
            let oldest = entries.lazy.filter({ !$0.value.asking }).min(by: { $0.value.wanted < $1.value.wanted })?.key
        {
            entries.removeValue(forKey: oldest)
        }
    }

    /// Starts the newest reply still owed a model's version when nothing else is out. One only the device's own
    /// model may write waits for it to rest without holding up another. An ask that
    /// ended unavailable is owed again once its rest has passed and it has attempts left; one that
    /// ended failed is not owed at all.
    private func consider() {
        let recipe = CleanSetting.current
        let anywhere = modelState(for: recipe, staysHere: false)
        let here = lock.withLock { entries.values.contains { $0.staysHere } }
            ? modelState(for: recipe, staysHere: true) : anywhere
        guard anywhere.available || here.available else { return }
        let now = clock()
        let rest = duty.restsUntil?.timeIntervalSince(now) ?? 0
        let (standsIn, standsInHere) = (filed(staysHere: false) != nil, filed(staysHere: true) != nil)
        let next = lock.withLock { () -> (String, Entry, String)? in
            guard !busy else { return nil }
            let resting = rest > 0 ? device.map(Self.deviceKey) : nil
            let owed = entries.compactMap { key, entry -> (key: String, entry: Entry, writer: String)? in
                let model = entry.staysHere ? here : anywhere
                guard let preferred = model.preferred, model.available,
                    entry.eligible, !entry.asking, entry.recipe.modelTidies,
                    entry.doneKey != preferred, entry.tries < Self.maxTries,
                    entry.lastTried.map { now.timeIntervalSince($0) >= NeuralGistPolicy.readinessHolds } ?? true,
                    entry.model == nil || !model.keys.contains(entry.modelKey ?? "")
                else { return nil }
                return (key, entry, preferred)
            }
            let free = owed.filter { $0.writer != resting || ($0.entry.staysHere ? standsInHere : standsIn) }
            let first = free.max { $0.entry.wanted < $1.entry.wanted }
            guard let pick = first else {
                if !owed.isEmpty { lookAgain(after: rest) }
                return nil
            }
            busy = true
            entries[pick.key]?.asking = true
            return pick
        }
        guard let (key, entry, target) = next else { return }
        Task.detached(priority: .utility) { [self] in
            let outcome = await tidy(entry)
            lock.withLock {
                busy = false
                entries[key]?.asking = false
                switch outcome {
                case .accepted(let result, let modelKey):
                    entries[key]?.doneKey = target
                    entries[key]?.model = result
                    entries[key]?.modelKey = modelKey
                case .failed:
                    entries[key]?.doneKey = target
                case .unavailable:
                    entries[key]?.tries += 1
                    entries[key]?.lastTried = clock()
                }
            }
            if case .accepted(let result, let modelKey) = outcome {
                cache.store(id: key, model: result, modelKey: modelKey)
            }
            let note = lock.withLock { onOutcome }
            switch outcome {
            case .accepted(let result, _):
                note?("clean: accepted by \(result.writer ?? "the rules") · \(key)")
            case .failed(let why):
                note?("clean: failed \(why) · \(key)")
            case .unavailable(let why):
                note?("clean: unavailable \(why) · \(key)")
            }
            CleanState.bump(key)
            consider()
        }
    }

    /// Called with the lock held.
    private func lookAgain(after rest: TimeInterval) {
        guard wake == nil else { return }
        wake = Task.detached(priority: .utility) { [weak self] in
            try? await Task.sleep(for: .seconds(rest))
            guard let self else { return }
            lock.withLock { self.wake = nil }
            consider()
        }
    }

    /// The model's version of one reply, checked; how the ask ended when there is none.
    private func tidy(_ entry: Entry) async -> Outcome {
        let blocks = CleanText.blocks(entry.source)
        let before = CleanText.proseWords(blocks)
        var prose = blocks
        var decisions: [CleanDecision] = []
        if entry.level.asksWithButtons { (decisions, prose) = CleanDecisions.read(blocks) }
        let base = entry.level == .edited ? CleanRules.edited(prose, isNarration: false) : prose
        guard let ask = CleanAsk.make(blocks: base, level: entry.level, rules: entry.recipe.ruleLine),
            let teller = teller(for: entry.recipe, staysHere: entry.staysHere)
        else { return .failed("nothing for a model") }
        let filed = filed(staysHere: entry.staysHere)
        func onDevice() async -> Outcome {
            await device(ask, entry: entry, base: base, prose: prose, decisions: decisions, before: before)
        }
        func onFiled(_ helper: ImageGenHelper) async -> Outcome {
            await yours(
                ask, helper: helper, entry: entry, base: base, prose: prose, decisions: decisions, before: before)
        }
        switch teller {
        case .yours(let helper):
            let outcome = await onFiled(helper)
            guard case .unavailable = outcome, readyDevice != nil else { return outcome }
            return await onDevice()
        case .device(let model):
            let mayNow = model.mayTell && (duty.restsUntil ?? .distantPast) <= clock()
            let outcome = mayNow || filed == nil ? await onDevice() : .unavailable("the device rests")
            guard case .unavailable = outcome, let filed else { return outcome }
            return await onFiled(filed)
        }
    }

    /// The filed model's version, where its server holds it in memory. One that gave no answer is left
    /// alone for a while where the device has a model to ask instead.
    private func yours(
        _ ask: CleanAsk, helper: ImageGenHelper, entry: Entry, base: [CleanBlock], prose: [CleanBlock],
        decisions: [CleanDecision], before: Int
    ) async -> Outcome {
        guard await ready(helper), let url = URL(string: helper.address + "/v1/chat/completions") else {
            return .unavailable("no model may tell")
        }
        let started = clock()
        lock.withLock { spent.asks += 1 }
        let answer = (try? await transport.post(url, body: ask.body(model: helper.model))).flatMap {
            ask.read(completion: $0)
        }
        if answer == nil, readyDevice != nil {
            lock.withLock { readiness = (helper.identity, false, clock()) }
            return .unavailable("no answer")
        }
        return land(
            answer, ask: ask, entry: entry, base: base, prose: prose, decisions: decisions, before: before,
            writer: helper.label ?? helper.model,
            place: YourModelWords.inSentence(YourModelWords.machine(of: helper)),
            took: clock().timeIntervalSince(started), modelKey: Self.yoursKey(helper))
    }

    private func device(
        _ ask: CleanAsk, entry: Entry, base: [CleanBlock], prose: [CleanBlock], decisions: [CleanDecision],
        before: Int
    ) async -> Outcome {
        guard let model = lock.withLock({ device }), model.isAvailable else {
            return .unavailable("no model may tell")
        }
        let key = Self.deviceKey(model)
        if let until = duty.restsUntil {
            let wait = until.timeIntervalSince(clock())
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        }
        guard model.mayTell, !NeuralGistDesk.shared.isBusy, duty.begin() else {
            return .unavailable("the model may not tell now")
        }
        lock.withLock { spent.asks += 1 }
        let started = clock()
        let answer = await withTaskGroup(of: CleanAnswer?.self) { group in
            group.addTask { await model.clean(ask) }
            group.addTask {
                try? await Task.sleep(for: .seconds(Self.longest))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        let took = clock().timeIntervalSince(started)
        duty.end(
            restingUntil: clock().addingTimeInterval(NeuralGistDevicePolicy.rest(afterTaking: took, warm: model.isWarm)))
        return land(
            answer, ask: ask, entry: entry, base: base, prose: prose, decisions: decisions, before: before,
            writer: model.name, place: model.place, took: took, modelKey: key)
    }

    private func land(
        _ answer: CleanAnswer?, ask: CleanAsk, entry: Entry, base: [CleanBlock], prose: [CleanBlock],
        decisions: [CleanDecision], before: Int, writer: String, place: String, took: TimeInterval,
        modelKey: String
    ) -> Outcome {
        lock.withLock {
            spent.modelSeconds += took
            spent.promptTokens += answer?.promptTokens ?? 0
            spent.answerTokens += answer?.answerTokens ?? 0
        }
        guard let answer else {
            note(rejected: "no answer")
            return .unavailable("no answer")
        }
        let cleaned: [CleanBlock]
        switch ask.shape {
        case .drop:
            cleaned = CleanCheck.applying(drop: answer.drop, to: base, keeps: entry.recipe.keeps)
        case .rewrite:
            switch CleanCheck.rewrite(answer.text ?? "", source: prose, level: entry.level, keeps: entry.recipe.keeps) {
            case .accepted(let blocks):
                cleaned = blocks
            case .rejected(let why):
                note(rejected: why)
                return .failed(why)
            }
        }
        lock.withLock { spent.accepted += 1 }
        return .accepted(
            Self.assemble(
                cleaned, from: prose, level: entry.level, recipe: entry.recipe, decisions: decisions, before: before,
                writer: writer, place: place),
            modelKey: modelKey)
    }

    private func note(rejected why: String) {
        lock.withLock { spent.rejected[why, default: 0] += 1 }
    }

    private func ready(_ helper: ImageGenHelper) async -> Bool {
        let key = helper.identity
        let now = clock()
        let held = lock.withLock { () -> Bool? in
            guard let readiness, readiness.key == key,
                now.timeIntervalSince(readiness.at) < NeuralGistPolicy.readinessHolds
            else { return nil }
            return readiness.ready
        }
        if let held { return held }
        let answer = await isReady(helper)
        lock.withLock { readiness = answer ? nil : (key, answer, now) }
        return answer
    }

    /// Tidies one reply with a model now, whatever is held, for a bench: the rules' version, the
    /// model's when it passed, and how long the model took.
    public func measure(
        _ text: String, level: CleanLevel, recipe: CleanRecipe, with model: any CleanDeviceModel
    ) async -> (rules: CleanResult, model: CleanResult?, seconds: Double, answer: CleanAnswer?, verdict: String) {
        let rules = Self.rules(text, level: level, recipe: recipe)
        let blocks = CleanText.blocks(text)
        let before = CleanText.proseWords(blocks)
        var prose = blocks
        var decisions: [CleanDecision] = []
        if level.asksWithButtons { (decisions, prose) = CleanDecisions.read(blocks) }
        let base = level == .edited ? CleanRules.edited(prose, isNarration: false) : prose
        guard let ask = CleanAsk.make(blocks: base, level: level, rules: recipe.ruleLine) else {
            return (rules, nil, 0, nil, "rules only")
        }
        let started = Date()
        let answer = await model.clean(ask)
        let seconds = Date().timeIntervalSince(started)
        let entry = Entry(rules: rules, model: nil, source: text, level: level, recipe: recipe, wanted: Date(), eligible: false)
        let before2 = lock.withLock { spent.rejected }
        let landed = land(
            answer, ask: ask, entry: entry, base: base, prose: prose, decisions: decisions, before: before,
            writer: model.name, place: model.place, took: seconds, modelKey: Self.deviceKey(model))
        let after = lock.withLock { spent.rejected }
        let why = after.first { before2[$0.key] != $0.value }?.key
        let result: CleanResult?
        if case .accepted(let accepted, _) = landed { result = accepted } else { result = nil }
        return (rules, result, seconds, answer, result != nil ? "accepted" : (why ?? "rejected"))
    }
}
