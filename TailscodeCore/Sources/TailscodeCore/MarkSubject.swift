import CodingAgentKit
import Foundation

/// Something that wears an icon a person may change.
public enum MarkSubject: Sendable, Hashable, Identifiable {
    /// A maker, a service or an agent, by the character it has of its own.
    case house(BrandMark)
    /// One model, whichever door it is reached through. `maker` is whose it is, where anyone knows.
    case model(id: String, name: String, maker: BrandMark?)

    /// The one a launch that photographs the picker names: a company as it is spelled, or after a `~` a model of
    /// that name nobody's list holds.
    public static func staged(_ name: String) -> MarkSubject? {
        guard name.hasPrefix("~") else { return BrandMark.allCases.first { $0.company == name }.map(MarkSubject.house) }
        let model = String(name.dropFirst())
        return .model(id: model.lowercased(), name: model, maker: .qwen)
    }

    /// The character such a launch dresses it in, by what the picker calls it or, in any language, by the name it
    /// is stored under.
    public static func stagedMark(_ name: String) -> BrandMark? {
        BrandMark(rawValue: name) ?? BrandMark.allCases.first { $0.character == name }
    }

    /// What such a launch wears: the character it names and, if it names one, a decoration, which may be `none`.
    public static func stagedChoice(_ fields: ArraySlice<String>) -> MarkChoice? {
        guard let mark = fields.first.flatMap(stagedMark) else { return nil }
        let corner = fields.dropFirst().first
        let badge: MarkChoice.Badge = corner == "none" ? .none : corner.flatMap(stagedMark).map(MarkChoice.Badge.mark) ?? .automatic
        return MarkChoice(mark: mark, badge: badge)
    }

    public var id: String {
        switch self {
        case .house(let mark): return "house:\(mark.rawValue)"
        case .model(let id, _, _): return "model:\(ModelNeedles.lastSegment(id).lowercased())"
        }
    }

    public var title: String {
        switch self {
        case .house(let mark): return mark.company
        case .model(_, let name, _): return name
        }
    }

    /// The character it wears when nobody chose one, which for a model may be nothing.
    public var own: BrandMark? {
        switch self {
        case .house(let mark): return mark
        case .model(_, _, let maker): return maker
        }
    }

    /// What it wears where nobody chose anything for it: its maker's avatar, the pack's or its own.
    public func automatic(in looks: MarkLooks = .current) -> BrandMark? {
        var bare = looks
        bare.set(MarkChoice(), for: self)
        return look(in: bare)?.mark
    }

    public func look(in looks: MarkLooks = .current) -> MarkLook? {
        switch self {
        case .house(let mark): return looks.house(mark)
        case .model(let id, let name, let maker):
            return looks.model(id: id, name: name, providerID: nil, maker: maker)
        }
    }

    /// A face wearing the look, as a chat with this model or this agent would show it.
    public func crest(in looks: MarkLooks = .current) -> AgentCrest {
        switch self {
        case .house(let mark) where mark.cast == .workers:
            return AgentCrest(
                agent: mark, name: mark.company, maker: nil,
                dress: looks.face(model: nil, providerID: nil, maker: nil, agent: mark))
        case .house(let mark):
            let look = looks.house(mark)
            return AgentCrest(
                agent: nil, name: mark.company, maker: mark,
                dress: MarkDress(hero: look.mark, corner: look.badge.map(MarkChoice.Badge.mark) ?? .none))
        case .model(let id, let name, let maker):
            return AgentCrest(
                agent: nil, name: name, maker: maker,
                dress: looks.face(model: id, name: name, providerID: nil, maker: maker, agent: nil))
        }
    }

    /// The line under its name: what it wears, and whether that was chosen here, comes from its maker
    /// or is its own.
    public func detail(in looks: MarkLooks = .current) -> String {
        guard let look = look(in: looks) else { return Localized.text("No avatar") }
        guard looks.choice(for: self).isAutomatic else { return Localized.text("%@, your choice", look.spoken) }
        if case .model(_, _, let maker?) = self, let choice = looks.houses[maker], !choice.isAutomatic,
            look == looks.house(maker)
        {
            return Localized.text("%1$@, like all of %2$@", look.spoken, maker.company)
        }
        if let pack = looks.pack, look.mark.pack == pack { return Localized.text("%1$@, from %2$@", look.spoken, pack.title) }
        return look.spoken
    }
}

/// What the Avatars page lists, read from what the person's servers offer.
public struct MarkCatalog: Sendable, Equatable {
    public struct Section: Sendable, Equatable, Identifiable {
        public let id: String
        public let title: String
        public let footer: String?
        public let subjects: [MarkSubject]
    }

    public let sections: [Section]

    /// The makers of every model on offer, the services they come through, the agents, and then the
    /// models, each under its maker. A thing dressed before and not on offer now is still listed, so
    /// it can be undressed.
    public init(models: [ModelInfo], agents: [AgentType], looks: MarkLooks = .current) {
        var makers: [BrandMark] = []
        var services: [BrandMark] = []
        var programs = agents.map(\.mark)
        var listed: [String: (subject: MarkSubject, maker: BrandMark?)] = [:]
        var order: [String] = []
        func add(_ mark: BrandMark?, to list: inout [BrandMark]) {
            if let mark, !list.contains(mark) { list.append(mark) }
        }
        for model in models {
            let maker = BrandMark.maker(
                id: model.id, name: model.name, providerID: model.agentName == nil ? model.providerID : nil)
            add(maker, to: &makers)
            if let door = BrandMark.door(model.providerID) {
                if door.cast == .workers { add(door, to: &programs) } else if door != maker { add(door, to: &services) }
            }
            let subject = MarkSubject.model(id: model.id, name: model.name, maker: maker)
            if listed[subject.id] == nil {
                listed[subject.id] = (subject, maker)
                order.append(subject.id)
            }
        }
        for held in looks.models {
            let subject = MarkSubject.model(id: held.id, name: held.name, maker: BrandMark.maker(id: held.id, name: held.name))
            if listed[subject.id] == nil {
                listed[subject.id] = (subject, subject.own)
                order.append(subject.id)
            }
        }
        for mark in looks.houses.keys.sorted(by: { $0.company < $1.company })
        where !makers.contains(mark) && !services.contains(mark) && !programs.contains(mark) {
            switch mark.cast {
            case .creatures: makers.append(mark)
            case .workers: programs.append(mark)
            case .places: services.append(mark)
            case .chess, .starmetal, .lanterns: break
            }
        }
        services.removeAll { makers.contains($0) || programs.contains($0) }
        func byName(_ marks: [BrandMark]) -> [MarkSubject] {
            marks.sorted { $0.company.localizedCaseInsensitiveCompare($1.company) == .orderedAscending }
                .map(MarkSubject.house)
        }
        var sections = [
            Section(
                id: "makers", title: Localized.text("Makers"),
                footer: Localized.text("A maker's avatar is worn by every model it makes."), subjects: byName(makers)),
            Section(id: "services", title: Localized.text("Services"), footer: nil, subjects: byName(services)),
            Section(id: "agents", title: Localized.text("Agents"), footer: nil, subjects: byName(programs)),
        ]
        let modelsByMaker = Dictionary(grouping: order.compactMap { listed[$0] }) { $0.maker?.company ?? "" }
        for company in modelsByMaker.keys.sorted(by: { ($0.isEmpty ? 1 : 0, $0.lowercased()) < ($1.isEmpty ? 1 : 0, $1.lowercased()) }) {
            sections.append(
                Section(
                    id: "models:\(company)",
                    title: company.isEmpty ? Localized.text("Other models") : Localized.text("%@ models", company),
                    footer: nil, subjects: (modelsByMaker[company] ?? []).map(\.subject)))
        }
        self.sections = sections.filter { !$0.subjects.isEmpty }
    }

    /// The sections with the things a search names: by their own name, their maker's, or the name of
    /// the character they wear.
    public func matching(_ query: String, looks: MarkLooks = .current) -> [Section] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return sections }
        return sections.compactMap { section in
            let kept = section.subjects.filter { subject in
                let text = [subject.title, subject.own?.company ?? "", subject.look(in: looks)?.spoken ?? ""]
                    .joined(separator: " ").lowercased()
                return words.allSatisfy(text.contains)
            }
            return kept.isEmpty
                ? nil : Section(id: section.id, title: section.title, footer: section.footer, subjects: kept)
        }
    }
}

/// The two halves of the picker, and what each offers.
public enum MarkSlot: Int, Sendable, CaseIterable {
    case icon
    case decoration

    public var title: String {
        switch self {
        case .icon: return Localized.text("Avatar")
        case .decoration: return Localized.text("Decoration")
        }
    }

    /// The characters to choose from, by their kind, that a search names.
    public static func shelves(_ query: String = "") -> [(cast: BrandMark.Cast, marks: [BrandMark])] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        return BrandMark.Cast.allCases.compactMap { cast in
            let marks = cast.marks.filter { mark in
                let text = "\(mark.character) \(mark.company)".lowercased()
                return words.allSatisfy(text.contains)
            }
            return marks.isEmpty ? nil : (cast, marks)
        }
    }

    /// Whether `mark` is what the choice puts here; nil asks about the automatic one.
    public func isChosen(_ mark: BrandMark?, in choice: MarkChoice) -> Bool {
        switch self {
        case .icon: return choice.mark == mark
        case .decoration: return choice.badge == (mark.map(MarkChoice.Badge.mark) ?? .automatic)
        }
    }

    public func choosing(_ mark: BrandMark?, in choice: MarkChoice) -> MarkChoice {
        var next = choice
        switch self {
        case .icon: next.mark = mark
        case .decoration: next.badge = mark.map(MarkChoice.Badge.mark) ?? .automatic
        }
        return next
    }
}

public enum MarkLookWords {
    public static var pageTitle: String { Localized.text("Avatars") }
    public static var pageDetail: String {
        Localized.text("Choose the avatar a model, its maker, a service or an agent wears, and one for its corner.")
            + " " + sharing
    }
    /// Where the choices go, or what they wait for.
    private static var sharing: String {
        MarkLookSync.shared.needsNewerServer
            ? Localized.text("Update your server to see the same avatars on every device.")
            : Localized.text("Every device that uses the same servers shows the same avatars.")
    }
    public static var cornerTitle: String { Localized.text("In the corner") }
    public static var automatic: String { Localized.text("Automatic") }
    public static var noDecoration: String { Localized.text("None") }
    public static var change: String { Localized.text("Change Avatar…") }
    public static var reset: String { Localized.text("Reset") }
    public static var resetAll: String { Localized.text("Reset All Avatars") }
    public static var search: String { Localized.text("Search models and avatars") }
    public static var searchAvatars: String { Localized.text("Search avatars") }

    /// "3 chosen", for the row that opens the page.
    public static func summary(_ looks: MarkLooks = .current) -> String {
        guard looks.count > 0 else { return looks.pack?.title ?? automatic }
        let chosen = Localized.text("%@ chosen", "\(looks.count)")
        return looks.pack.map { "\($0.title), \(chosen)" } ?? chosen
    }
}
