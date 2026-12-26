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

/// The armies of the chess sets: four cut from stone (`AvatarPack.chess`) and four forged from star metal with a light
/// of their own in it (`AvatarPack.starmetal`).
public enum ChessArmy: String, Sendable, CaseIterable {
    case ivory, onyx, jade, ruby
    case starBlack, starWhite, starRed, starGreen

    public static let stones: [ChessArmy] = [.ivory, .onyx, .jade, .ruby]
    public static let metals: [ChessArmy] = [.starBlack, .starWhite, .starRed, .starGreen]

    var pack: AvatarPack { light == nil ? .chess : .starmetal }

    public var title: String {
        switch self {
        case .ivory: return Localized.text("Ivory")
        case .onyx: return Localized.text("Onyx")
        case .jade: return Localized.text("Jade")
        case .ruby: return Localized.text("Ruby")
        case .starBlack: return Localized.text("Black")
        case .starWhite: return Localized.text("White")
        case .starRed: return Localized.text("Red")
        case .starGreen: return Localized.text("Green")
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
        case .starBlack: return isDark ? "#a98cff" : "#5a3fc4"
        case .starWhite: return isDark ? "#dcefff" : "#9db3cc"
        case .starRed: return isDark ? "#ff4a66" : "#ee2f58"
        case .starGreen: return isDark ? "#45f0a0" : "#10a76c"
        }
    }

    /// What the light in its metal looks like; nil for an army of stone. The forge has the same (`starmetal_plan.py`).
    var light: FaceRGB? {
        switch self {
        case .ivory, .onyx, .jade, .ruby: return nil
        case .starBlack: return FaceRGB(0.604, 0.420, 1)
        case .starWhite: return FaceRGB(0.208, 0.769, 1)
        case .starRed: return FaceRGB(1, 0.329, 0.439)
        case .starGreen: return FaceRGB(0.208, 0.961, 0.604)
        }
    }

    /// The army of star metal that takes the place of one of stone, for the same makers.
    var forged: ChessArmy {
        switch self {
        case .ivory, .starBlack: return .starBlack
        case .onyx, .starWhite: return .starWhite
        case .jade, .starGreen: return .starGreen
        case .ruby, .starRed: return .starRed
        }
    }

    /// The army of stone a maker's models stand in: the one whose stone is nearest the colour that maker already has, and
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
    /// Which piece of a chess set this is, or nil for one that is of none.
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

    /// What a piece is called: the armies' words are written out whole, since a language bends the stone's name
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
        case (.starBlack, .king): return Localized.text("Black King")
        case (.starBlack, .queen): return Localized.text("Black Queen")
        case (.starBlack, .rook): return Localized.text("Black Rook")
        case (.starBlack, .bishop): return Localized.text("Black Bishop")
        case (.starBlack, .knight): return Localized.text("Black Knight")
        case (.starBlack, .pawn): return Localized.text("Black Pawn")
        case (.starWhite, .king): return Localized.text("White King")
        case (.starWhite, .queen): return Localized.text("White Queen")
        case (.starWhite, .rook): return Localized.text("White Rook")
        case (.starWhite, .bishop): return Localized.text("White Bishop")
        case (.starWhite, .knight): return Localized.text("White Knight")
        case (.starWhite, .pawn): return Localized.text("White Pawn")
        case (.starRed, .king): return Localized.text("Red King")
        case (.starRed, .queen): return Localized.text("Red Queen")
        case (.starRed, .rook): return Localized.text("Red Rook")
        case (.starRed, .bishop): return Localized.text("Red Bishop")
        case (.starRed, .knight): return Localized.text("Red Knight")
        case (.starRed, .pawn): return Localized.text("Red Pawn")
        case (.starGreen, .king): return Localized.text("Green King")
        case (.starGreen, .queen): return Localized.text("Green Queen")
        case (.starGreen, .rook): return Localized.text("Green Rook")
        case (.starGreen, .bishop): return Localized.text("Green Bishop")
        case (.starGreen, .knight): return Localized.text("Green Knight")
        case (.starGreen, .pawn): return Localized.text("Green Pawn")
        }
    }
}
