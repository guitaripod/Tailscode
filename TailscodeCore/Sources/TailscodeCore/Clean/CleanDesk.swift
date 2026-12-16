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

/// When the device's own model was last put to work by Clean, so Megatron's In short, which runs
/// on the same model, waits its turn: together they keep the device's model to the share
/// `NeuralGistDevicePolicy` allows one of them.
public final class DeviceModelDuty: @unchecked Sendable {
    /// The one duty every desk on the device shares; a check makes its own.
    public static let shared = DeviceModelDuty()
    private let lock = NSLock()
    private var until: Date?
    private var working = false

    public init() {}

    public func isFree(_ now: Date) -> Bool {
        lock.withLock { !working && (until.map { now >= $0 } ?? true) }
    }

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
}

/// A reply as a person reads it at one stop.
public struct CleanResult: Sendable, Equatable {
    public let text: String
    public let decisions: [CleanDecision]
    public let wordsBefore: Int
    public let wordsAfter: Int
    /// The model that tidied it; nil when the rules did.
    public let writer: String?
    public let place: String?
}

/// Tidies replies. The rules answer at once, on the thread that asks, and are kept; a model's
/// version is asked for only for replies a client marks as worth it (the newest answers), one at a
/// time, the newest first, and lands later with a change notice. The person's own model is asked
/// only at an address on their own network and only while its server holds it in memory; the
/// device's own only while the app is in front, cool and not saving power, resting twice as long
/// as its last tidying took. Nothing is written to disk.
public final class CleanDesk: @unchecked Sendable {
    public static let shared = CleanDesk()
    public static let heldReplies = 160
    /// The longest a model may take for one reply before the rules' version stands.
    public static let longest: TimeInterval = 45

    public enum Teller: Sendable {
        case yours(ImageGenHelper)
        case device(any CleanDeviceModel)
    }

    private struct Entry {
        var rules: CleanResult
        var model: CleanResult?
        var source: String
        var level: CleanLevel
        var recipe: CleanRecipe
        var wanted: Date
        var eligible: Bool
        var asking = false
        var done = false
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
    private var entries: [String: Entry] = [:]
    private var liveKeys: [String: Date] = [:]
    private static let liveWindow: TimeInterval = 10
    private var busy = false
    private var device: (any CleanDeviceModel)?
    private var muted = false
    private var spent = Cost()
    private var readiness: (key: String, ready: Bool, at: Date)?

    public init(
        transport: any NeuralGistTransport = NeuralGistURLTransport(),
        clock: @escaping @Sendable () -> Date = { Date() },
        helper: @escaping @Sendable () -> ImageGenHelper? = { YourModelStore.current() },
        isReady: @escaping @Sendable (ImageGenHelper) async -> Bool = NeuralGistDesk.inMemory,
        duty: DeviceModelDuty = .shared
    ) {
        self.transport = transport
        self.clock = clock
        self.helper = helper
        self.isReady = isReady
        self.duty = duty
    }

    /// No model is asked: a check or a bench reads the rules alone.
    public var isMuted: Bool {
        get { lock.withLock { muted } }
        set { lock.withLock { muted = newValue } }
    }

    public var cost: Cost { lock.withLock { spent } }

    public func resetCost() { lock.withLock { spent = Cost() } }

    public func useDevice(_ model: (any CleanDeviceModel)?) {
        lock.withLock { device = model }
    }

    /// Who would tidy now with a model: the person's own when one is filed on their network, the
    /// device's when it has one, nobody when the person chose the rules alone.
    public func teller(for recipe: CleanRecipe) -> Teller? {
        guard !isMuted, recipe.modelTidies else { return nil }
        if let helper = helper(), YourModelStore.isPrivate(helper) { return .yours(helper) }
        if let device = lock.withLock({ device }), device.isAvailable { return .device(device) }
        return nil
    }

    /// The reply at a stop. Answers from what is held or from the rules, never waiting; when
    /// `eligible`, a model's version is asked for if one may write and none is held. `writing` is
    /// whether a model's version is still owed: being written, or waiting its turn.
    public func result(
        key: String, text: String, level: CleanLevel, recipe: CleanRecipe, eligible: Bool
    ) -> (result: CleanResult, writing: Bool) {
        let id = Self.id(key: key, text: text, level: level, recipe: recipe)
        let now = clock()
        let held = lock.withLock { () -> Entry? in
            guard var entry = entries[id] else { return nil }
            entry.wanted = now
            entry.eligible = entry.eligible || eligible
            entries[id] = entry
            return entry
        }
        if let held {
            if eligible, !held.done, !held.asking { consider(id) }
            return (held.model ?? held.rules, owed(id, recipe: recipe))
        }
        let began = DispatchTime.now().uptimeNanoseconds
        let rules = Self.rules(text, level: level, recipe: recipe)
        let took = DispatchTime.now().uptimeNanoseconds &- began
        lock.withLock {
            spent.rules += 1
            spent.rulesNanoseconds &+= took
            entries[id] = Entry(
                rules: rules, model: nil, source: text, level: level, recipe: recipe, wanted: now, eligible: eligible)
            evict()
        }
        if eligible { consider(id) }
        return (rules, owed(id, recipe: recipe))
    }

    /// Remembers that a reply was drawn while it was still being written, so the model's version
    /// owed when it settles is held until it lands rather than the rules' version being read
    /// twice. A chat opened onto a finished reply was never streamed here, so it draws the rules'
    /// version at once and the model's lands in place.
    public func noteLive(key: String) {
        let now = clock()
        lock.withLock {
            liveKeys[key] = now
            guard liveKeys.count > Self.heldReplies else { return }
            liveKeys = liveKeys.filter { now.timeIntervalSince($0.value) < Self.liveWindow }
        }
    }

    /// Whether `key` was written onto a screen here a moment ago.
    public func wasLive(key: String) -> Bool {
        let now = clock()
        return lock.withLock {
            guard let at = liveKeys[key] else { return false }
            guard now.timeIntervalSince(at) < Self.liveWindow else {
                liveKeys[key] = nil
                return false
            }
            return true
        }
    }

    /// Whether a model's version of a reply is being written or will be once the one out lands.
    private func owed(_ id: String, recipe: CleanRecipe) -> Bool {
        guard let entry = lock.withLock({ entries[id] }), !entry.done else { return false }
        return entry.asking || (entry.eligible && teller(for: recipe) != nil)
    }

    static func id(key: String, text: String, level: CleanLevel, recipe: CleanRecipe) -> String {
        "\(key)|\(level.rawValue)|\(recipe.stamp)|\(text.utf8.count)"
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
                keeps: recipe.keeps, into: CleanRules.shortened(prose, level: level), from: prose)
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

    /// Forgets everything tidied: the person's model changed.
    public func forgetAll() {
        lock.withLock {
            entries.removeAll()
            liveKeys.removeAll()
            readiness = nil
        }
        CleanState.bump()
    }

    private func evict() {
        guard entries.count > Self.heldReplies else { return }
        let oldest = entries.filter { !$0.value.asking }.sorted { $0.value.wanted < $1.value.wanted }
            .prefix(entries.count - Self.heldReplies)
        for (id, _) in oldest { entries.removeValue(forKey: id) }
    }

    /// Starts the newest reply still owed a model's version when nothing else is out.
    private func consider(_ id: String) {
        guard teller(for: CleanSetting.current) != nil else { return }
        let next = lock.withLock { () -> (String, Entry)? in
            guard !busy else { return nil }
            let owed = entries.filter { $0.value.eligible && !$0.value.done && !$0.value.asking }
            guard let pick = owed.max(by: { $0.value.wanted < $1.value.wanted }) else { return nil }
            busy = true
            entries[pick.key]?.asking = true
            return (pick.key, pick.value)
        }
        guard let (key, entry) = next else { return }
        Task.detached(priority: .utility) { [self] in
            let landed = await tidy(entry)
            lock.withLock {
                busy = false
                entries[key]?.asking = false
                entries[key]?.done = true
                if let landed { entries[key]?.model = landed }
            }
            CleanState.bump(key)
            consider(key)
        }
    }

    /// The model's version of one reply, checked; nil when no model may write, or what it wrote
    /// did not pass.
    private func tidy(_ entry: Entry) async -> CleanResult? {
        let blocks = CleanText.blocks(entry.source)
        let before = CleanText.proseWords(blocks)
        var prose = blocks
        var decisions: [CleanDecision] = []
        if entry.level.asksWithButtons { (decisions, prose) = CleanDecisions.read(blocks) }
        let base = entry.level == .edited ? CleanRules.edited(prose, isNarration: false) : prose
        guard let ask = CleanAsk.make(blocks: base, level: entry.level, rules: entry.recipe.ruleLine),
            let teller = teller(for: entry.recipe)
        else { return nil }
        let started = clock()
        let answer: CleanAnswer?
        let writer: String
        let place: String
        switch teller {
        case .yours(let helper):
            guard await ready(helper), let url = URL(string: helper.address + "/v1/chat/completions") else {
                return await device(ask, entry: entry, base: base, prose: prose, decisions: decisions, before: before)
            }
            lock.withLock { spent.asks += 1 }
            answer = (try? await transport.post(url, body: ask.body(model: helper.model))).flatMap {
                ask.read(completion: $0)
            }
            writer = helper.label ?? helper.model
            place = YourModelWords.inSentence(YourModelWords.machine(of: helper))
        case .device:
            return await device(ask, entry: entry, base: base, prose: prose, decisions: decisions, before: before)
        }
        return land(
            answer, ask: ask, entry: entry, base: base, prose: prose, decisions: decisions, before: before,
            writer: writer, place: place, took: clock().timeIntervalSince(started))
    }

    private func device(
        _ ask: CleanAsk, entry: Entry, base: [CleanBlock], prose: [CleanBlock], decisions: [CleanDecision],
        before: Int
    ) async -> CleanResult? {
        guard let model = lock.withLock({ device }), model.isAvailable else { return nil }
        if let until = duty.restsUntil {
            let wait = until.timeIntervalSince(clock())
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
        }
        guard model.mayTell, !NeuralGistDesk.shared.isBusy, duty.begin() else { return nil }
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
            writer: model.name, place: model.place, took: took)
    }

    private func land(
        _ answer: CleanAnswer?, ask: CleanAsk, entry: Entry, base: [CleanBlock], prose: [CleanBlock],
        decisions: [CleanDecision], before: Int, writer: String, place: String, took: TimeInterval
    ) -> CleanResult? {
        lock.withLock {
            spent.modelSeconds += took
            spent.promptTokens += answer?.promptTokens ?? 0
            spent.answerTokens += answer?.answerTokens ?? 0
        }
        guard let answer else {
            note(rejected: "no answer")
            return nil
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
                return nil
            }
        }
        lock.withLock { spent.accepted += 1 }
        return Self.assemble(
            cleaned, from: prose, level: entry.level, recipe: entry.recipe, decisions: decisions, before: before,
            writer: writer, place: place)
    }

    private func note(rejected why: String) {
        lock.withLock { spent.rejected[why, default: 0] += 1 }
    }

    private func ready(_ helper: ImageGenHelper) async -> Bool {
        let key = helper.address + "|" + helper.model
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
            writer: model.name, place: model.place, took: seconds)
        let after = lock.withLock { spent.rejected }
        let why = after.first { before2[$0.key] != $0.value }?.key
        return (rules, landed, seconds, answer, landed != nil ? "accepted" : (why ?? "rejected"))
    }
}
