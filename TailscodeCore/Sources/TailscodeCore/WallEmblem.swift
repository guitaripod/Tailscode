import Foundation

/// What an agent wears for the model driving it: the mark of the house that made the model, a weight
/// for which of that house's models it is, and a heat for the effort it runs at. All three are read
/// from its own chip, so what it wears never says more than the words beside it do.
public struct WallEmblem: Sendable, Equatable {
    public static let pips = 5

    /// The mark of the house that made the model; nil for a model no house claims.
    public let mark: BrandMark?
    /// How heavy the model is among its maker's, 0 the lightest to 3 the flagship.
    public let rank: Int
    /// The effort's tier, 0 cold to 5 hot; nil when the model decides or the word is not known.
    public let heat: Int?
    /// Whether the chat runs at ultracode, which is a power and not a level.
    public let power: Bool
    /// The model's own hue, before a theme or the night has a say.
    public let hue: WallInk

    public init?(chip: ModelChip?) {
        guard let chip, !chip.name.isEmpty else { return nil }
        let maker = chip.family.map(BrandMark.init(family:)) ?? BrandMark.maker(id: chip.name)
        let mark = MarkLooks.current.model(id: chip.name, name: nil, providerID: nil, maker: maker)?.mark
        self.mark = mark
        rank = Self.rank(family: chip.family, name: chip.name)
        power = ModelDial.isPower(chip.effort)
        heat = chip.effort.flatMap(ModelDial.rank)
        hue = WallInk(
            hex: chip.family.map { ModelTint.authoredHex($0, isDark: true) } ?? mark?.ownHex
                ?? ModelTint.bucketHex(ModelTint.hueBucket(chip.name)))
    }

    /// How many of the five pips are lit: the tier for a level, all of them for the power, and nil
    /// when the effort is not a thing that can be counted, which draws no pips at all.
    public var litPips: Int? {
        if power { return Self.pips }
        return heat.map { min(Self.pips, max(0, $0)) }
    }

    private static let lightWords: Set<String> = [
        "nano", "mini", "lite", "flash", "small", "tiny", "fast", "instant", "air", "micro", "haiku",
        "spark", "edge",
    ]
    private static let heavyWords: Set<String> = [
        "pro", "large", "plus", "opus", "codex", "heavy", "reasoner", "thinking", "big",
    ]
    private static let topWords: Set<String> = ["max", "ultra", "fable", "mythos", "ultimate"]

    /// Claude's members rank by name. Anyone else's model ranks by the word its name carries for
    /// its size, a light word winning over a heavy one because `codex-mini` is a mini, then by the
    /// parameter count a local build wears, and sits in the middle when the name says neither.
    static func rank(family: ModelTint.Family?, name: String) -> Int {
        switch family {
        case .fable: return 3
        case .opus: return 2
        case .sonnet: return 1
        case .haiku: return 0
        default: break
        }
        let words = name.lowercased().split { !($0.isLetter || $0.isNumber || $0 == ".") }.map(String.init)
        if words.contains(where: lightWords.contains) { return 0 }
        if words.contains(where: topWords.contains) { return 3 }
        if words.contains(where: heavyWords.contains) { return 2 }
        for word in words {
            guard word.hasSuffix("b"), let billions = Double(word.dropLast()) else { continue }
            if billions <= 9 { return 0 }
            if billions <= 40 { return 1 }
            return billions <= 130 ? 2 : 3
        }
        return 1
    }
}

extension WallEmblem {
    private static let shelfLock = NSLock()
    nonisolated(unsafe) private static var shelf: [ModelChip: WallEmblem] = [:]
    private static let shelfLimit = 64

    /// What is worn for `chip`, read once per model and effort: every reading asks it of every agent, and
    /// it parses the name and a colour.
    static func worn(for chip: ModelChip?) -> WallEmblem? {
        guard let chip, !chip.name.isEmpty else { return nil }
        shelfLock.lock()
        defer { shelfLock.unlock() }
        if let kept = shelf[chip] { return kept }
        guard let made = WallEmblem(chip: chip) else { return nil }
        if shelf.count >= shelfLimit { shelf.removeAll(keepingCapacity: true) }
        shelf[chip] = made
        return made
    }
}
