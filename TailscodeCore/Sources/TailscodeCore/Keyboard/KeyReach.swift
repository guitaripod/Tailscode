import Foundation

/// The ground one written key covers: its chords, and the contexts they are heard in.
struct KeyReach: Sendable {
    let chords: [KeyChord]
    let contexts: Set<KeyContext>
    let isApproval: Bool

    init?(_ spec: String, for definition: ShortcutDefinition) {
        guard let parsed = KeySpec.parse(spec) else { return nil }
        chords = parsed.chords
        contexts = (parsed.contexts ?? definition.contexts).intersection(definition.contexts)
        isApproval = definition.approval
    }

    /// How another key stands in this one's way, or nothing when both can be reached. A decision's
    /// letters are only ever weighed against each other, since they answer nothing but an approval.
    func clash(with other: KeyReach) -> ShortcutEditor.Conflict.Kind? {
        guard isApproval == other.isApproval, isApproval || !contexts.isDisjoint(with: other.contexts) else { return nil }
        if chords == other.chords { return .sameKey }
        guard !isApproval, chords.first == other.chords.first, chords.count != other.chords.count else { return nil }
        return chords.count < other.chords.count ? .startsSequence : .beginsWithKey
    }
}

extension ShortcutRegistry {
    /// The keys every action stands on once a person's file has had its say.
    ///
    /// A key the app ships steps aside, without a word, for one the person gave to something else, so
    /// an update that puts a new action on a key never takes it from a hand already using it.
    static func standing(_ overrides: [String: [String]]) -> [String: [String]] {
        let claims = overrides.flatMap { id, specs in
            definition(id).map { definition in specs.compactMap { KeyReach($0, for: definition) } } ?? []
        }
        return Dictionary(
            uniqueKeysWithValues: all.map { definition in
                if let chosen = overrides[definition.id] { return (definition.id, chosen) }
                guard !claims.isEmpty else { return (definition.id, definition.defaults) }
                let free = definition.defaults.filter { spec in
                    guard let shipped = KeyReach(spec, for: definition) else { return true }
                    return !claims.contains { $0.clash(with: shipped) != nil }
                }
                return (definition.id, free)
            })
    }
}
