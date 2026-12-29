import CodingAgentKit
import Foundation

/// The icon something wears: a character and, where one is asked for, a second one standing small in
/// its upper right corner.
///
/// `BrandMark` says who somebody is, and that never changes: which models are one house's and which
/// agent is that house's own are read from it. This is what they wear, which a person may choose
/// (`MarkLooks`). A place that draws an icon draws a look; a place that reasons reads the mark.
public struct MarkLook: Sendable, Hashable {
    public let mark: BrandMark
    /// The decoration in the upper right corner.
    public let badge: BrandMark?

    public init(_ mark: BrandMark, badge: BrandMark? = nil) {
        self.mark = mark
        self.badge = badge
    }

    /// The colour the look is drawn in, which is its character's.
    public func hex(in palette: Palette) -> String? { mark.hex(in: palette) }
    public func hex(onCanvas canvas: String, isDark: Bool) -> String? { mark.hex(onCanvas: canvas, isDark: isDark) }

    /// "Moth with Diver", for a screen reader where the look itself is the subject.
    public var spoken: String {
        guard let badge else { return mark.character }
        return Localized.text("%1$@ with %2$@", mark.character, badge.character)
    }

    /// Where the parts stand in a flat drawing, as shares of its side: the character gives up a
    /// little of its size and moves to the lower left, a round is cut out of it, and the decoration
    /// is drawn in the round. Faces have a layout of their own, at the size of a face.
    public enum Layout {
        public static let mark = 0.84
        public static let badge = 0.5
        /// The air between the two, cut out of the character.
        public static let gap = 0.05

        public struct Square: Sendable, Equatable {
            public let x: Double
            public let y: Double
            public let side: Double
        }

        /// The character's square in a drawing `side` across.
        public static func mark(side: Double, hasBadge: Bool) -> Square {
            guard hasBadge else { return Square(x: 0, y: 0, side: side) }
            return Square(x: 0, y: side * (1 - mark), side: side * mark)
        }

        public static func badge(side: Double) -> Square {
            Square(x: side * (1 - badge), y: 0, side: side * badge)
        }

        /// The square round what is cut out of the character.
        public static func cut(side: Double) -> Square {
            let inner = badge(side: side), gap = side * gap
            return Square(x: inner.x - gap, y: inner.y - gap, side: inner.side + 2 * gap)
        }
    }

    /// The look of a model's maker, with what the person chose for that model or that maker.
    public static func maker(id: String, name: String? = nil, providerID: String? = nil) -> MarkLook? {
        MarkLooks.current.model(
            id: id, name: name, providerID: providerID,
            maker: BrandMark.maker(id: id, name: name, providerID: providerID))
    }

    /// The same for a model as it was picked.
    public static func maker(of selection: ModelSelection, in catalog: [ModelInfo]) -> MarkLook? {
        MarkLooks.current.model(
            id: selection.modelID, name: nil, providerID: selection.providerID,
            maker: BrandMark.maker(of: selection, in: catalog))
    }

    /// The look of a provider, a service or an agent by the id it is filed under.
    public static func door(_ id: String) -> MarkLook? { house(BrandMark.door(id)) }

    public static func heading(_ sectionID: String) -> MarkLook? { house(BrandMark.heading(sectionID)) }

    /// What a house, a service or a program wears.
    public static func house(_ mark: BrandMark?) -> MarkLook? { mark.map(MarkLooks.current.house) }
}

/// What a person chose for one thing: a character in place of its own, a decoration, either or both.
public struct MarkChoice: Sendable, Hashable, Codable {
    public enum Badge: Sendable, Hashable {
        /// Whatever the app would put there by itself.
        case automatic
        case none
        case mark(BrandMark)
    }

    /// Nil keeps the thing's own.
    public var mark: BrandMark?
    public var badge: Badge

    public init(mark: BrandMark? = nil, badge: Badge = .automatic) {
        self.mark = mark
        self.badge = badge
    }

    public var isAutomatic: Bool { mark == nil && badge == .automatic }

    private enum CodingKeys: String, CodingKey { case mark, badge }
    private static let noBadge = "none"

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        mark = (try? values.decodeIfPresent(String.self, forKey: .mark))?.flatMap(BrandMark.init(rawValue:))
        let written = (try? values.decodeIfPresent(String.self, forKey: .badge)) ?? nil
        badge = written.map { $0 == Self.noBadge ? .none : BrandMark(rawValue: $0).map(Badge.mark) ?? .automatic } ?? .automatic
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(mark?.rawValue, forKey: .mark)
        switch badge {
        case .automatic: break
        case .none: try values.encode(Self.noBadge, forKey: .badge)
        case .mark(let mark): try values.encode(mark.rawValue, forKey: .badge)
        }
    }
}

/// What stands in the corner where nobody chose a decoration.
public enum MarkCorner: String, Sendable, CaseIterable, Codable {
    /// The agent running the model, where it is another house's than the model's.
    case agent
    /// The service the model is reached through.
    case service
    case nothing

    public var title: String {
        switch self {
        case .agent: return Localized.text("Agent")
        case .service: return Localized.text("Service")
        case .nothing: return Localized.text("Nothing")
        }
    }

    public var detail: String {
        switch self {
        case .agent: return Localized.text("A chat's face shows the agent when the model comes from another maker.")
        case .service: return Localized.text("Models and faces show the service the model is reached through.")
        case .nothing: return Localized.text("Only the decorations you choose are drawn.")
        }
    }
}

/// Every icon a person chose, by what it was chosen for.
///
/// Three things can be dressed, and the most exact one wins, for the character and for the
/// decoration each on its own: one model; a house, which is a maker, a service or a program and by
/// that every model, chip and heading that would wear its character; and, for what is left, the pack
/// worn whole and the rule for the corner. So a person can turn all of a maker's models into one animal, single one of them
/// out, and hang a mark of their own on that one, and none of the three undoes another.
public struct MarkLooks: Sendable, Equatable, Codable {
    /// A model by the words it is known by, which is what an id, a listed name and the short name on
    /// a chip have in common.
    public struct Model: Sendable, Hashable, Codable {
        public let id: String
        public let name: String
        public var choice: MarkChoice

        init(id: String, name: String, choice: MarkChoice) {
            self.id = id
            self.name = name
            self.choice = choice
        }
    }

    public private(set) var models: [Model]
    public private(set) var houses: [BrandMark: MarkChoice]
    public var corner: MarkCorner
    /// The pack worn whole: what a model and a maker wear where nobody chose anything for them.
    public var pack: AvatarPack?

    /// Every choice by the words of the model it was made for, and by the short word that model goes by
    /// where the word says which model it is.
    private var named: [String: MarkChoice] = [:]
    private var short: [String: MarkChoice] = [:]

    public static let automatic = MarkLooks()

    public init() {
        models = []
        houses = [:]
        corner = .agent
    }

    /// The choices as `MarkLookLedger` reads them, the models with the latest chosen last.
    init(models: [Model], houses: [BrandMark: MarkChoice], corner: MarkCorner, pack: AvatarPack? = nil) {
        self.models = models
        self.houses = houses
        self.corner = corner
        self.pack = pack
        index()
    }

    public var isAutomatic: Bool { models.isEmpty && houses.isEmpty && corner == .agent && pack == nil }
    /// How many things wear something chosen.
    public var count: Int { models.count + houses.count }

    /// The choice itself, as a settings page edits it.
    public func choice(for subject: MarkSubject) -> MarkChoice {
        switch subject {
        case .house(let mark): return houses[mark] ?? MarkChoice()
        case .model(let id, _, _): return models.first { $0.id == Self.key(id) }?.choice ?? MarkChoice()
        }
    }

    public mutating func set(_ choice: MarkChoice, for subject: MarkSubject) {
        switch subject {
        case .house(let mark): houses[mark] = choice.isAutomatic ? nil : choice
        case .model(let id, let name, _):
            let key = Self.key(id)
            models.removeAll { $0.id == key }
            if !choice.isAutomatic { models.append(Model(id: key, name: name, choice: choice)) }
            index()
        }
    }

    func model(id: String, name: String?, providerID: String?, maker: BrandMark?) -> MarkLook? {
        let own = choice(ofModel: id, name)
        let house = maker.flatMap { houses[$0] }
        let set = maker.flatMap { pack?.avatar(model: id, name: name, maker: $0) }
        guard let mark = own?.mark ?? house?.mark ?? set ?? maker else { return nil }
        return MarkLook(mark, badge: badge(own, house) { service(providerID, besides: maker) })
    }

    public func house(_ mark: BrandMark) -> MarkLook {
        let choice = houses[mark]
        return MarkLook(choice?.mark ?? pack?.avatar(maker: mark) ?? mark, badge: badge(choice) { nil })
    }

    /// What a face wears for an agent and the model it thinks with. One whose model nobody knows, as a
    /// bookmark's or a new chat's that is left to the server, wears what its own house does.
    func face(
        model: String?, name: String? = nil, providerID: String?, maker: BrandMark?, agent: BrandMark?
    ) -> MarkDress {
        guard !isAutomatic else { return .automatic }
        let isOwn = maker.map { agent?.isKin(of: $0) == true } ?? true
        let own = model.flatMap { choice(ofModel: $0, name) }
        let house = maker.flatMap { houses[$0] }
        let program = isOwn ? agent.flatMap { houses[$0] } : nil
        let home = maker == nil ? agent?.home.flatMap { houses[$0] } : nil
        let hero = own?.mark ?? house?.mark ?? program?.mark ?? home?.mark ?? set(model, name, maker, agent)
        for choice in [own, house, program, home] {
            switch choice?.badge {
            case .mark(let mark): return MarkDress(hero: hero, corner: .mark(mark))
            case .some(.none): return MarkDress(hero: hero, corner: .none)
            default: continue
            }
        }
        switch corner {
        case .nothing: return MarkDress(hero: hero, corner: .none)
        case .service:
            let service = service(providerID, besides: maker)
            return MarkDress(hero: hero, corner: service.map(MarkChoice.Badge.mark) ?? .none)
        case .agent:
            guard !isOwn, let agent else { return MarkDress(hero: hero, corner: .automatic) }
            return MarkDress(hero: hero, corner: houses[agent]?.mark.map(MarkChoice.Badge.mark) ?? .automatic)
        }
    }

    /// What the pack worn whole puts on a face: the model's avatar, or its house's where nobody knows the model.
    private func set(_ model: String?, _ name: String?, _ maker: BrandMark?, _ agent: BrandMark?) -> BrandMark? {
        guard let pack else { return nil }
        guard let maker else { return agent?.home.flatMap(pack.avatar(maker:)) }
        return model.map { pack.avatar(model: $0, name: name, maker: maker) } ?? pack.avatar(maker: maker)
    }

    private func badge(_ choices: MarkChoice?..., automatic: () -> BrandMark?) -> BrandMark? {
        for case let choice? in choices {
            switch choice.badge {
            case .mark(let mark): return mark
            case .none: return nil
            case .automatic: continue
            }
        }
        return automatic()
    }

    /// The service a model is reached through, where the rule asks for it and it is not simply the
    /// maker's own.
    private func service(_ providerID: String?, besides maker: BrandMark?) -> BrandMark? {
        guard corner == .service, let providerID, let door = BrandMark.door(providerID),
            maker.map({ !door.isKin(of: $0) }) ?? true
        else { return nil }
        return houses[door]?.mark ?? door
    }

    /// The choice made for this very model, else the one made for the name it goes by: a server lists
    /// `opus` and its chats answer as `claude-opus-5-6`, which is the same Opus on every chip. A choice
    /// for one version stays that version's.
    private func choice(ofModel id: String, _ name: String?) -> MarkChoice? {
        guard !models.isEmpty else { return nil }
        let key = Self.key(id)
        return named[Self.word(key)] ?? name.flatMap { named[Self.word($0)] }
            ?? named[Self.word(Self.withoutWindow(key))] ?? short[Self.word(ModelBadge.shortName(id))]
    }

    /// One id for a model whichever door it is reached through.
    private static func key(_ id: String) -> String { ModelNeedles.lastSegment(id).lowercased() }

    /// An id without the window it is asked to run in, `[1m]`, which is no other model.
    private static func withoutWindow(_ key: String) -> String {
        key.hasSuffix("]") ? key.lastIndex(of: "[").map { String(key[..<$0]) } ?? key : key
    }

    /// A name without its spaces, marks and capitals, so "Opus 5.2" and "opus-5-2" are one word, and
    /// without the day it came out, which one server writes after an id and the next leaves out.
    private static func word(_ name: String) -> String {
        var words = name.lowercased().split { !($0.isLetter || $0.isNumber) }
        if words.count > 1, let day = words.last, day.count == 8, day.hasPrefix("20"), day.allSatisfy(\.isNumber) {
            words.removeLast()
        }
        return words.joined()
    }

    /// Files every choice, a model's own id over a name another goes by. "Opus" is said of every version
    /// of it, so only a choice made for the alias itself is filed under that word.
    private mutating func index() {
        named = [:]
        short = [:]
        for model in models { named[Self.word(model.name)] = model.choice }
        for model in models {
            let own = Self.word(model.id), word = Self.word(ModelBadge.shortName(model.id))
            named[own] = model.choice
            if word == own || !ModelNeedles.isClaude(model.id) { short[word] = model.choice }
        }
        named[""] = nil
        short[""] = nil
    }

    private enum CodingKeys: String, CodingKey { case models, houses, corner, pack }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        models = (try? values.decodeIfPresent([Model].self, forKey: .models)) ?? []
        let written = (try? values.decodeIfPresent([String: MarkChoice].self, forKey: .houses)) ?? [:]
        houses = Dictionary(uniqueKeysWithValues: written.compactMap { name, choice in
            BrandMark(rawValue: name).map { ($0, choice) }
        })
        corner = (try? values.decodeIfPresent(MarkCorner.self, forKey: .corner)) ?? .agent
        pack = (try? values.decodeIfPresent(AvatarPack.self, forKey: .pack)) ?? nil
        models.removeAll { $0.choice.isAutomatic }
        houses = houses.filter { !$0.value.isAutomatic }
        index()
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(models, forKey: .models)
        try values.encode(Dictionary(uniqueKeysWithValues: houses.map { ($0.key.rawValue, $0.value) }), forKey: .houses)
        try values.encode(corner, forKey: .corner)
        try values.encodeIfPresent(pack, forKey: .pack)
    }

    /// The person's choices on this device, read once for every change of them.
    public static var current: MarkLooks { MarkLookStore.current }
}

/// What a face wears in place of what `AgentCrest` would read by itself.
public struct MarkDress: Sendable, Hashable {
    public let hero: BrandMark?
    public let corner: MarkChoice.Badge

    public static let automatic = MarkDress(hero: nil, corner: .automatic)
}

/// Keeps the choices on the device, each with the moment it was made (`MarkLookLedger`), and hands
/// what changed to `MarkLookSync`, which is how every other device comes to wear it.
public enum MarkLookStore {
    public static let key = "tailscode.icons.looks"
    static let sharedKey = "tailscode.icons.shared"
    public static let didChange = Notification.Name("tailscode.icons.didChange")

    private static let lock = NSLock()
    nonisolated(unsafe) private static var memo: (ledger: MarkLookLedger, looks: MarkLooks, unit: QuotaUnit)?
    /// The unit a widget was handed by its app, whose own settings it cannot read.
    nonisolated(unsafe) private static var lent: QuotaUnit?
    nonisolated(unsafe) private static var posed: MarkLooks?
    /// What the demo world wears, or nil in the real one; read once for every coming and going of the demo.
    nonisolated(unsafe) private static var demo: MarkLooks??

    public static var current: MarkLooks { lock.withLock { stagedLocked() ?? heldLocked().looks } }

    /// The looks that stand over the person's own for now: a pose, or the demo world's.
    private static func stagedLocked() -> MarkLooks? { posed ?? demoLocked() }

    private static func demoLocked() -> MarkLooks? {
        if let demo { return demo }
        let looks = demoLooks(over: heldLocked().looks, isDemo: DemoMode.isActive)
        demo = .some(looks)
        return looks
    }

    /// The demo world is dressed as somebody's who gave their models avatars one at a time (`MarkLooks.mixed`), unless
    /// the person here chose their own, which it then shows. What is put on in the demo ends with it.
    static func demoLooks(over own: MarkLooks, isDemo: Bool) -> MarkLooks? {
        guard isDemo else { return nil }
        return own.isAutomatic ? .mixed : own
    }

    static func demoDidChange() {
        lock.withLock { demo = nil }
        StoreNotice.post(didChange)
    }

    /// Every choice as the devices share it.
    static var choices: [String: SharedChoice] { lock.withLock { heldLocked().ledger.choices } }

    private static func heldLocked() -> (ledger: MarkLookLedger, looks: MarkLooks, unit: QuotaUnit) {
        if let memo { return memo }
        let defaults = UserDefaults.standard
        let ledger = MarkLookLedger(shared: defaults.data(forKey: sharedKey), looks: defaults.data(forKey: key))
        let read = (ledger, ledger.looks, ledger.unit)
        memo = read
        return read
    }

    /// Changes the choices as one step with the read it starts from.
    public static func update(_ change: (inout MarkLooks) -> Void) {
        enum Outcome { case nothing, pose, choice }
        let outcome: Outcome = lock.withLock {
            let before = stagedLocked() ?? heldLocked().looks
            var looks = before
            change(&looks)
            guard looks != before else { return .nothing }
            if posed != nil {
                posed = looks
                return .pose
            }
            if demoLocked() != nil {
                demo = .some(looks)
                return .pose
            }
            var ledger = heldLocked().ledger
            ledger.record(from: before, to: looks)
            keepLocked(ledger)
            return .choice
        }
        guard outcome != .nothing else { return }
        StoreNotice.post(didChange)
        if outcome == .choice { MarkLookSync.shared.schedule() }
    }

    /// What the person counts limits and costs in.
    static var unit: QuotaUnit { lock.withLock { lent ?? heldLocked().unit } }

    static func choose(unit: QuotaUnit) {
        let isNew = lock.withLock { () -> Bool in
            var ledger = heldLocked().ledger
            guard ledger.unit != unit else { return false }
            ledger.record(unit: unit)
            keepLocked(ledger)
            return true
        }
        guard isNew else { return }
        StoreNotice.post(MoneySetting.didChange)
        MarkLookSync.shared.schedule()
    }

    static func lend(unit: QuotaUnit?) { lock.withLock { lent = unit } }

    /// Folds in what a server holds. Returns whether it knew something this device did not.
    @discardableResult
    static func merge(_ choices: [String: SharedChoice]) -> Bool {
        let (learned, redraws, recounts) = lock.withLock {
            let before = heldLocked()
            var ledger = before.ledger
            guard ledger.choices.merge(choices) else { return (false, false, false) }
            keepLocked(ledger)
            let after = heldLocked()
            return (true, stagedLocked() == nil && after.looks != before.looks, after.unit != before.unit)
        }
        if redraws { StoreNotice.post(didChange) }
        if recounts { StoreNotice.post(MoneySetting.didChange) }
        return learned
    }

    /// Wears `looks` in memory alone until it is given nil: nothing is written and no server is told, so
    /// a check or a staged screen that dresses models never changes what the person wears.
    public static func pose(_ looks: MarkLooks?) {
        lock.withLock { posed = looks }
        StoreNotice.post(didChange)
    }

    /// The plain choices are written beside the shared ones, for a version from before those.
    private static func keepLocked(_ ledger: MarkLookLedger) {
        let looks = ledger.looks, defaults = UserDefaults.standard
        memo = (ledger, looks, ledger.unit)
        if let data = try? JSONEncoder().encode(ledger.choices) { defaults.set(data, forKey: sharedKey) }
        if looks.isAutomatic {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(looks) {
            defaults.set(data, forKey: key)
        }
    }

    /// Reads the stored choices again: another window or a settings file changed them.
    public static func reload() {
        lock.withLock { memo = nil }
        StoreNotice.post(didChange)
    }
}
