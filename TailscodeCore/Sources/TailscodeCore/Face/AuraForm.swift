import Foundation

/// The form an agent's power takes at the effort its chat runs at, climbing the ladder Akira
/// Toriyama drew a fighter's power on: a model asked only to answer stays untransformed and gives
/// off plain white ki only while it works; medium, the everyday level, is the gold form a fighter
/// wears all day to get used to it; high is the gold run through with lightning; xhigh, the slow
/// one for hard problems, is the towering blaze that takes longest to reach and drains as it
/// burns; max crosses into god ki, a calm crimson flame that is smaller than the blaze and
/// stronger for it; and ultracode, which stacks a fan-out of agents on the top tier, is god ki
/// with the gold form's power stacked on it, the blue flame that glitters. The gold forms grow by
/// the multipliers the guidebooks give them (fifty, a hundred, four hundred), and the god forms
/// are told by the quality of their flame, not its size. A level nobody here knows, the model
/// deciding, and no level at all stay plain: a power that cannot be read is not drawn.
public enum AuraForm: Int, Sendable, CaseIterable, Hashable, Comparable {
    case plain, gold, charged, towering, crimson, azure

    public static func read(effort: String?) -> AuraForm {
        guard let effort, let entry = EffortVocabulary.entry(effort) else { return .plain }
        switch entry.role {
        case .power: return .azure
        case .off, .floor, .automatic: return .plain
        case .level:
            switch entry.tier {
            case 2: return .gold
            case 3: return .charged
            case 4: return .towering
            case 5: return .crimson
            default: return .plain
            }
        }
    }

    public static func < (lhs: AuraForm, rhs: AuraForm) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Whether the form is god ki, whose flame is soft and slow rather than spiked and flickering.
    var isDivine: Bool { self == .crimson || self == .azure }
}

extension AgentCrest {
    /// The same agent powered to `form`.
    public func wearing(_ form: AuraForm) -> AgentCrest {
        AgentCrest(agent: agent, name: name, maker: maker, form: form)
    }

    /// The effort a listed conversation runs at, read the way its chip reads it: this device's
    /// pick first, since the server's record lags a pick until the next turn and files ultracode
    /// under the tier beneath it.
    static func effort(of entry: SessionEntry) -> String? {
        EffortPreferenceStore.effort(forKey: "\(entry.profileID)/\(entry.session.id)") ?? entry.session.reasoningEffort
    }
}
