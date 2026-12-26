import CodingAgentKit
import Foundation

/// A themed set of avatars that belong to no maker: drawn, sculpted and lit by the app's own scripts, so none of
/// them is anybody else's work. A pack is worn whole, when every model wears the avatar the pack has for it, or one
/// avatar at a time, given to whatever the person likes. How one is made is in `docs/avatar-packs.md`.
public enum AvatarPack: String, Sendable, CaseIterable, Identifiable, Codable {
    case chess, starmetal, lanterns

    public struct Shelf: Sendable, Equatable {
        public let title: String
        public let avatars: [BrandMark]
    }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .chess: return Localized.text("Chess Masters")
        case .starmetal: return Localized.text("Starmetal Chess")
        case .lanterns: return Localized.text("Origami Lanterns")
        }
    }

    /// What the pack is and how it dresses the models, in a sentence or two.
    public var detail: String {
        switch self {
        case .chess:
            return Localized.text(
                "Six pieces in four stones. The piece shows how strong a model is, the stone who made it.")
        case .starmetal:
            return Localized.text(
                "A chess set forged from star metal. The light in it climbs with the level of power, and its colour shows who made the model.")
        case .lanterns:
            return Localized.text(
                "Six animals folded from paper, each with a lamp inside. The light spreads from the heart with the level of power, and the paper shows who made the model.")
        }
    }

    /// The same in the few words there is room for beside its avatars (`WelcomeAvatars`).
    public var line: String {
        switch self {
        case .chess: return Localized.text("Chess pieces with faces, in four stones.")
        case .starmetal: return Localized.text("Chess with light running through the metal.")
        case .lanterns: return Localized.text("Folded paper with a lamp inside.")
        }
    }

    public var shelves: [Shelf] {
        switch self {
        case .chess: return Self.shelves(of: ChessArmy.stones)
        case .starmetal: return Self.shelves(of: ChessArmy.metals)
        case .lanterns:
            return LanternPaper.allCases.map { paper in
                Shelf(title: paper.title, avatars: LanternAnimal.allCases.compactMap { BrandMark.lantern(paper, $0) })
            }
        }
    }

    private static func shelves(of armies: [ChessArmy]) -> [Shelf] {
        armies.map { army in Shelf(title: army.title, avatars: ChessPiece.allCases.compactMap { BrandMark.chess(army, $0) }) }
    }

    public var avatars: [BrandMark] { shelves.flatMap(\.avatars) }

    /// The few who stand for the pack on its row and at the head of its page.
    public var cover: [BrandMark] {
        switch self {
        case .chess: return [.jadeRook, .rubyKnight, .ivoryQueen, .onyxKing, .jadeBishop, .ivoryPawn]
        case .starmetal: return [.starWhiteRook, .starRedKnight, .starBlackQueen, .starGreenKing, .starWhiteBishop, .starBlackPawn]
        case .lanterns: return [.snowHare, .roseWolf, .indigoDragon, .snowCrane, .fernOwl, .roseKoi]
        }
    }

    /// Who stands on the stage at the head of the pack's page, left to right: each at a level of its own, the
    /// tallest at the highest, so the page shows what the pack looks like in every fire.
    public struct Stand: Sendable, Hashable {
        public let avatar: BrandMark
        public let tier: PowerTier
        /// How tall it stands beside the tallest.
        public let share: Double
    }

    public var podium: [Stand] {
        switch self {
        case .chess:
            return [
                Stand(avatar: .ivoryPawn, tier: .one, share: 0.56), Stand(avatar: .jadeRook, tier: .three, share: 0.72),
                Stand(avatar: .ivoryQueen, tier: .five, share: 1), Stand(avatar: .onyxKing, tier: .four, share: 0.72),
                Stand(avatar: .rubyKnight, tier: .two, share: 0.56),
            ]
        case .starmetal:
            return [
                Stand(avatar: .starGreenPawn, tier: .one, share: 0.56), Stand(avatar: .starWhiteQueen, tier: .three, share: 0.72),
                Stand(avatar: .starBlackKing, tier: .five, share: 1), Stand(avatar: .starRedKnight, tier: .four, share: 0.72),
                Stand(avatar: .starGreenRook, tier: .two, share: 0.56),
            ]
        case .lanterns:
            return [
                Stand(avatar: .roseKoi, tier: .one, share: 0.56), Stand(avatar: .fernOwl, tier: .three, share: 0.72),
                Stand(avatar: .roseDragon, tier: .five, share: 1), Stand(avatar: .snowCrane, tier: .four, share: 0.72),
                Stand(avatar: .indigoWolf, tier: .two, share: 0.56),
            ]
        }
    }

    /// Whether every model wears the pack.
    public func isWorn(in looks: MarkLooks = .current) -> Bool { looks.pack == self }

    /// The pack's row: that it is worn, or what it holds.
    public func summary(in looks: MarkLooks = .current) -> String {
        isWorn(in: looks) ? AvatarWords.worn : Localized.text("%@ avatars", "\(avatars.count)")
    }

    /// What a model wears while the pack is worn whole.
    func avatar(model id: String, name: String?, maker: BrandMark) -> BrandMark? {
        guard maker.cast == .creatures else { return nil }
        switch self {
        case .chess: return BrandMark.chess(.of(maker), .of(model: id, name: name))
        case .starmetal: return BrandMark.chess(ChessArmy.of(maker).forged, .of(model: id, name: name))
        case .lanterns: return BrandMark.lantern(LanternPaper(.of(maker)), LanternAnimal(.of(model: id, name: name)))
        }
    }

    /// What a maker itself wears then. A service and an agent keep their own, so what a model is reached through
    /// and what runs it are still told apart from it.
    func avatar(maker: BrandMark) -> BrandMark? {
        guard maker.cast == .creatures else { return nil }
        switch self {
        case .chess: return BrandMark.chess(.of(maker), .king)
        case .starmetal: return BrandMark.chess(ChessArmy.of(maker).forged, .king)
        case .lanterns: return BrandMark.lantern(LanternPaper(.of(maker)), .dragon)
        }
    }
}

extension AgentCrest {
    /// An avatar standing for itself, burning at `tier` with nothing in its corner.
    public static func showing(_ avatar: BrandMark, at tier: PowerTier) -> AgentCrest {
        AgentCrest(agent: nil, name: avatar.character, maker: avatar, tier: tier, dress: MarkDress(hero: avatar, corner: .none))
    }
}

extension BrandMark {
    /// The pack the avatar came in, or nil for one of the app's own cast.
    public var pack: AvatarPack? { chess?.army.pack ?? (lantern == nil ? nil : .lanterns) }
}

/// Which avatars a copy may put on something: the app's own cast always, and a pack where Pro is held, on a copy
/// that sells Pro. It is asked when one is chosen and never of one that is worn, so nothing is undressed when Pro
/// ends or when another device, which asked nothing, chose it. Looking at a pack is free everywhere.
public enum AvatarGate {
    public static func allows(_ avatar: BrandMark?, hasProAccess: Bool, sells: Bool, demo: Bool) -> Bool {
        avatar?.pack == nil || hasProAccess || !sells || demo
    }

    public static var requirement: String { Localized.text("Avatar packs are part of Tailscode Pro.") }
    public static var pitch: String {
        Localized.text(
            "Dress every model at once, or give one avatar to one model. They burn at every level of power, and every device shows the same.")
    }
    public static let symbol = "theatermasks.fill"
    public static var perk: ProOffer.Perk {
        ProOffer.Perk(
            symbol: symbol, text: Localized.text("Avatar packs: chess sets, star metal and paper lanterns for your models"))
    }
}

/// Everything one avatar can be given to, and what it is given to now: the other way round from the picker, which
/// starts from a model and looks for an avatar.
public struct AvatarWearers: Sendable, Equatable {
    public enum Standing: Sendable, Equatable {
        /// The person gave it this avatar.
        case chosen
        /// It wears the avatar with its maker or with the whole pack.
        case follows
        case no
    }

    public let avatar: BrandMark
    private let catalog: MarkCatalog

    public init(_ avatar: BrandMark, catalog: MarkCatalog) {
        self.avatar = avatar
        self.catalog = catalog
    }

    /// The things to give it to that a search names, those that wear it now first and under a heading of their own.
    public func sections(_ query: String = "", looks: MarkLooks = .current) -> [MarkCatalog.Section] {
        let offered = catalog.matching(query, looks: looks)
        let wearing = offered.flatMap(\.subjects).filter { standing($0, looks: looks) != .no }
        guard !wearing.isEmpty else { return offered }
        let worn = MarkCatalog.Section(id: "wearing", title: AvatarWords.wornBy, footer: nil, subjects: wearing)
        return [worn]
            + offered.compactMap { section in
                let rest = section.subjects.filter { !wearing.contains($0) }
                return rest.isEmpty
                    ? nil : MarkCatalog.Section(id: section.id, title: section.title, footer: nil, subjects: rest)
            }
    }

    public func standing(_ subject: MarkSubject, looks: MarkLooks = .current) -> Standing {
        if looks.choice(for: subject).mark == avatar { return .chosen }
        return subject.look(in: looks)?.mark == avatar ? .follows : .no
    }

    /// Gives it the avatar, or takes back the one the person gave it. One that only follows is given it for good.
    public func toggle(_ subject: MarkSubject, in looks: inout MarkLooks) {
        var choice = looks.choice(for: subject)
        choice.mark = choice.mark == avatar ? nil : avatar
        looks.set(choice, for: subject)
    }

    /// Who wears it, in a few words for under its picture: the first and how many more. A name with the way to it
    /// written before it (`router/Model`) is named last, and without the way.
    public static func summary(of avatar: BrandMark, in catalog: MarkCatalog, looks: MarkLooks = .current) -> String? {
        let names = AvatarWearers(avatar, catalog: catalog).sections(looks: looks).first { $0.id == "wearing" }?.subjects.map(\.title) ?? []
        guard let first = names.first(where: { !$0.contains("/") }) ?? names.first else { return nil }
        let short = first.split(separator: "/").last.map(String.init) ?? first
        return names.count == 1 ? short : "\(short) +\(names.count - 1)"
    }
}

public enum AvatarWords {
    public static var packs: String { Localized.text("Packs") }
    public static var wearSet: String { Localized.text("Wear the Whole Set") }
    public static var takeOff: String { Localized.text("Take It Off") }
    /// What wearing the set does, under its button.
    public static var setDetail: String {
        Localized.text("Every model wears its own from the set. What you chose yourself stays.")
    }
    public static var worn: String { Localized.text("Worn") }
    public static var wornBy: String { Localized.text("Worn by") }
    public static var giveTo: String { Localized.text("Give it to a model, a maker, a service or an agent.") }
    /// The head of what the person dressed themselves, one thing at a time.
    public static var given: String { Localized.text("Chosen by you") }
    public static var searchWearers: String { Localized.text("Search models and makers") }

    /// How one thing on an avatar's page stands to it, or nil where it wears another.
    public static func standing(_ standing: AvatarWearers.Standing, _ subject: MarkSubject, looks: MarkLooks = .current) -> String {
        switch standing {
        case .chosen: return Localized.text("Your choice")
        case .follows: return subject.detail(in: looks)
        case .no: return subject.look(in: looks)?.spoken ?? Localized.text("No avatar")
        }
    }
}
