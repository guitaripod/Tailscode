import Foundation

/// What a chess avatar is: the piece says how strong the model wearing it is among its maker's own.
public enum ChessPiece: String, Sendable, CaseIterable {
    case king, queen, rook, bishop, knight, pawn

    /// The piece a model plays, read off the words of its name: the largest a maker has is its king, the one that
    /// writes code its knight, the one that thinks first its bishop, the quick one its rook and the smallest a pawn.
    /// A name that says none of it is the model the maker is known for, its queen.
    static func of(model id: String, name: String?) -> ChessPiece {
        let words = ModelNeedles.words(ModelNeedles.lastSegment(id)).union(ModelNeedles.words(name ?? ""))
        if let word = ranks.first(where: { !$0.words.isDisjoint(with: words) }) { return word.piece }
        return isSmall(words) ? .pawn : .queen
    }

    /// Read from the top: a small coder is a pawn before it is a knight.
    private static let ranks: [(piece: ChessPiece, words: Set<String>)] = [
        (.pawn, ["haiku", "mini", "nano", "lite", "small", "tiny", "micro", "instant", "e2b", "e4b"]),
        (.knight, ["codex", "code", "coder", "coding", "codestral", "devstral", "build", "composer"]),
        (.bishop, ["reasoner", "reasoning", "thinking", "think", "research", "r1", "r2", "o1", "o3", "o4"]),
        (.rook, ["sonnet", "flash", "fast", "turbo", "air", "medium", "speed", "lightning"]),
        (.king, ["fable", "mythos", "ultra", "pro", "max", "large", "heavy"]),
        (.queen, ["opus"]),
    ]

    /// Whether a name gives a size, `8b`, of nine billion or less.
    private static func isSmall(_ words: Set<String>) -> Bool {
        words.contains { word in
            guard word.hasSuffix("b"), let size = Double(word.dropLast()) else { return false }
            return size <= 9
        }
    }
}

/// The four armies of the set, each cut from a stone of its own.
public enum ChessArmy: String, Sendable, CaseIterable {
    case ivory, onyx, jade, ruby

    public var title: String {
        switch self {
        case .ivory: return Localized.text("Ivory")
        case .onyx: return Localized.text("Onyx")
        case .jade: return Localized.text("Jade")
        case .ruby: return Localized.text("Ruby")
        }
    }

    /// The colour the army is known by. It keeps clear of the fire a character burns in the way every other
    /// character's does (`BrandMarkTests`).
    func hex(isDark: Bool) -> String {
        switch self {
        case .ivory: return isDark ? "#efe2ff" : "#a78fd6"
        case .onyx: return isDark ? "#8f78ff" : "#4a35a8"
        case .jade: return isDark ? "#3fe29b" : "#12a56b"
        case .ruby: return isDark ? "#ff3f55" : "#f5325f"
        }
    }

    /// The army a maker's models stand in: the one whose stone is nearest the colour that maker already has, and
    /// for the four most played a side each, so the two that meet most often are white and black.
    static func of(_ maker: BrandMark) -> ChessArmy {
        switch maker {
        case .claude, .anthropic, .claudeCode, .mistral, .nvidia, .upstage, .cohere, .nova, .ai21, .appleIntelligence:
            return .ivory
        case .openAI, .codex, .zai, .microsoft, .perplexity, .liquid, .ibm, .reflection, .nous, .aionLabs:
            return .onyx
        case .gemini, .gemma, .antigravity, .deepSeek, .meta, .kimi, .moonshot, .stepFun, .inception, .reka: return .jade
        default: return .ruby
        }
    }
}

extension BrandMark {
    /// Which piece of the chess set this is, or nil for one that is not of it.
    public var chess: (army: ChessArmy, piece: ChessPiece)? { Self.chessmen[self] }

    static func chess(_ army: ChessArmy, _ piece: ChessPiece) -> BrandMark? {
        BrandMark(rawValue: army.rawValue + piece.rawValue.capitalized)
    }

    private static let chessmen: [BrandMark: (army: ChessArmy, piece: ChessPiece)] = {
        var all: [BrandMark: (army: ChessArmy, piece: ChessPiece)] = [:]
        for army in ChessArmy.allCases {
            for piece in ChessPiece.allCases { chess(army, piece).map { all[$0] = (army, piece) } }
        }
        return all
    }()

    /// What a piece is called: the four armies' words are written out whole, since a language bends the stone's name
    /// to the piece's.
    static func chessName(_ army: ChessArmy, _ piece: ChessPiece) -> String {
        switch (army, piece) {
        case (.ivory, .king): return Localized.text("Ivory King")
        case (.ivory, .queen): return Localized.text("Ivory Queen")
        case (.ivory, .rook): return Localized.text("Ivory Rook")
        case (.ivory, .bishop): return Localized.text("Ivory Bishop")
        case (.ivory, .knight): return Localized.text("Ivory Knight")
        case (.ivory, .pawn): return Localized.text("Ivory Pawn")
        case (.onyx, .king): return Localized.text("Onyx King")
        case (.onyx, .queen): return Localized.text("Onyx Queen")
        case (.onyx, .rook): return Localized.text("Onyx Rook")
        case (.onyx, .bishop): return Localized.text("Onyx Bishop")
        case (.onyx, .knight): return Localized.text("Onyx Knight")
        case (.onyx, .pawn): return Localized.text("Onyx Pawn")
        case (.jade, .king): return Localized.text("Jade King")
        case (.jade, .queen): return Localized.text("Jade Queen")
        case (.jade, .rook): return Localized.text("Jade Rook")
        case (.jade, .bishop): return Localized.text("Jade Bishop")
        case (.jade, .knight): return Localized.text("Jade Knight")
        case (.jade, .pawn): return Localized.text("Jade Pawn")
        case (.ruby, .king): return Localized.text("Ruby King")
        case (.ruby, .queen): return Localized.text("Ruby Queen")
        case (.ruby, .rook): return Localized.text("Ruby Rook")
        case (.ruby, .bishop): return Localized.text("Ruby Bishop")
        case (.ruby, .knight): return Localized.text("Ruby Knight")
        case (.ruby, .pawn): return Localized.text("Ruby Pawn")
        }
    }
}
