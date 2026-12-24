import Foundation

/// How hard a chat's effort drives its agent, as the one ladder everything that shows power climbs:
/// at rest nothing is shown, and five tiers follow, for a medium effort, a high one, the slow one
/// for hard problems, the most a model can think, and the fan-out of agents stacked on top of that.
/// What a tier looks, sounds and feels like is a `PowerStyle`'s to say and is never asked here, so a
/// design is changed without touching anything that reads an effort. A level nobody here knows, the
/// model deciding, and no level at all are at rest: a power that cannot be read is not drawn.
public enum PowerTier: Int, Sendable, CaseIterable, Hashable, Comparable {
    case rest, one, two, three, four, five

    /// The highest there is.
    public static let top = PowerTier.five
    /// Every tier that shows itself, lowest first.
    public static let lit: [PowerTier] = [.one, .two, .three, .four, .five]

    public static func read(effort: String?) -> PowerTier {
        guard let effort, let entry = EffortVocabulary.entry(effort) else { return .rest }
        switch entry.role {
        case .power: return .top
        case .off, .floor, .automatic: return .rest
        case .level:
            switch entry.tier {
            case 2: return .one
            case 3: return .two
            case 4: return .three
            case 5: return .four
            default: return .rest
            }
        }
    }

    /// The tier a prompt box stands at: the top while its words summon the power or a turn runs on
    /// it, and otherwise the level its control says.
    public static func read(effort: String?, summoned: Bool) -> PowerTier {
        summoned ? .top : read(effort: effort)
    }

    public static func < (lhs: PowerTier, rhs: PowerTier) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension AgentCrest {
    /// The same agent powered to `tier`, in what the person chose for it.
    public func wearing(_ tier: PowerTier) -> AgentCrest {
        AgentCrest(agent: agent, name: name, maker: maker, tier: tier, dress: dress)
    }

    /// The effort a listed conversation's agent wears: the one its last message went out at
    /// (`SentEffort`), never a level picked and not yet sent.
    public static func effort(of entry: SessionEntry) -> String? {
        SentEffort.effort(forKey: SentEffort.key(profileID: entry.profileID, sessionID: entry.session.id))
            ?? SentEffort.served(by: entry.session)
    }
}
