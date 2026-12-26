import Foundation

/// Which avatars a newcomer's models wear: the table the welcome offers, a row for the app's own cast and one for every
/// pack, each showing five of its own, alive, at the five levels of power. It is a choice and never a step: whoever
/// passes it by has the app's own cast, and Settings has the same choice for good.
public struct WelcomeAvatars: Sendable, Equatable {
    public struct Option: Sendable, Equatable, Identifiable {
        /// The pack the row puts on, or nil for the app's own cast.
        public let pack: AvatarPack?
        public let title: String
        /// What the set is, in a few words beside its avatars.
        public let line: String
        /// Who stands in the row, one to a level from the lowest to the highest, all as tall as each other.
        public let stands: [AvatarPack.Stand]
        public let isChosen: Bool
        /// Whether a press opens Pro first, which the row says before it is pressed.
        public let needsPro: Bool

        public var id: String { pack?.rawValue ?? "cast" }
        /// What a screen reader says of the row.
        public var spoken: String { (["\(title). \(line)"] + (needsPro ? [AvatarGate.requirement] : [])).joined(separator: " ") }
    }

    /// One of the five columns: the level its avatars burn at, and what that level is called.
    public struct Level: Sendable, Equatable {
        public let tier: PowerTier
        public let title: String
    }

    public let title: String
    public let caption: String
    public let levels: [Level]
    public let options: [Option]

    /// The table as things stand.
    /// - Parameters:
    ///   - style: What the levels are named after.
    ///   - isOpen: Whether this copy may put an avatar on now (`AvatarGate`).
    public static func reading(looks: MarkLooks = .current, style: PowerStyle = .standard, isOpen: (BrandMark?) -> Bool) -> WelcomeAvatars {
        WelcomeAvatars(
            title: Localized.text("Choose your avatars"),
            caption: Localized.text("Each model has one, and it burns brighter the more power you give it. Start with a set, then give any model its own in Settings."),
            levels: PowerTier.lit.map { Level(tier: $0, title: style.title($0) ?? "") },
            options: ([nil] + AvatarPack.allCases.map(Optional.some)).map { pack in
                Option(
                    pack: pack, title: pack?.title ?? Localized.text("Original Cast"),
                    line: pack?.line ?? Localized.text("An animal for every maker of models."), stands: stands(of: pack),
                    isChosen: looks.pack == pack, needsPro: looks.pack != pack && !isOpen(pack?.avatars.first))
            })
    }

    private static func stands(of pack: AvatarPack?) -> [AvatarPack.Stand] {
        let stands = pack?.podium.sorted { $0.tier.rawValue < $1.tier.rawValue }.map(\.avatar)
        return zip(stands ?? [.gemma, .kimi, .gemini, .openAI, .claude], PowerTier.lit).map { AvatarPack.Stand(avatar: $0, tier: $1, share: 1) }
    }

    /// The word on a row that a press opens Pro for: the product's own name, the same in every language.
    public static let mark = "Pro"
}
