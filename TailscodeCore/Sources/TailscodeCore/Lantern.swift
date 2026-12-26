import Foundation

/// The animals of the origami lanterns (`AvatarPack.lanterns`), each the rank a piece of a chess set is.
public enum LanternAnimal: String, Sendable, CaseIterable {
    case dragon, crane, hare, owl, wolf, koi

    init(_ rank: ChessPiece) {
        switch rank {
        case .king: self = .dragon
        case .queen: self = .crane
        case .rook: self = .hare
        case .bishop: self = .owl
        case .knight: self = .wolf
        case .pawn: self = .koi
        }
    }
}

/// The papers the lanterns are folded from: which one says who made the model.
public enum LanternPaper: String, Sendable, CaseIterable {
    case snow, indigo, fern, rose

    /// The paper of whoever has `army` in the chess sets, so a maker's models stay together in every pack.
    init(_ army: ChessArmy) {
        switch army.forged {
        case .starBlack: self = .snow
        case .starWhite: self = .indigo
        case .starGreen: self = .fern
        default: self = .rose
        }
    }

    public var title: String {
        switch self {
        case .snow: return Localized.text("Snow Paper")
        case .indigo: return Localized.text("Indigo Paper")
        case .fern: return Localized.text("Fern Paper")
        case .rose: return Localized.text("Rose Paper")
        }
    }

    /// The colour the paper is known by, clear of every fire as every other character's is (`BrandMarkTests`).
    func hex(isDark: Bool) -> String {
        switch self {
        case .snow: return isDark ? "#fff1dc" : "#b9a9c9"
        case .indigo: return isDark ? "#8a82ff" : "#3c3fb0"
        case .fern: return isDark ? "#4be08e" : "#149a5c"
        case .rose: return isDark ? "#ff4d7a" : "#e62e62"
        }
    }

    /// The lamp behind the paper. The folding has the same (`lantern_plan.py`).
    var light: FaceRGB {
        switch self {
        case .snow: return FaceRGB(1, 0.690, 0.290)
        case .indigo: return FaceRGB(0.357, 0.420, 1)
        case .fern: return FaceRGB(0.184, 0.839, 0.451)
        case .rose: return FaceRGB(1, 0.247, 0.451)
        }
    }
}

extension BrandMark {
    /// Which of the origami lanterns this is, or nil for one that is none.
    public var lantern: (paper: LanternPaper, animal: LanternAnimal)? { Self.lanterns[self] }

    static func lantern(_ paper: LanternPaper, _ animal: LanternAnimal) -> BrandMark? {
        BrandMark(rawValue: paper.rawValue + animal.rawValue.capitalized)
    }

    private static let lanterns: [BrandMark: (paper: LanternPaper, animal: LanternAnimal)] = {
        var all: [BrandMark: (paper: LanternPaper, animal: LanternAnimal)] = [:]
        for paper in LanternPaper.allCases {
            for animal in LanternAnimal.allCases { lantern(paper, animal).map { all[$0] = (paper, animal) } }
        }
        return all
    }()

    /// What a lantern is called, written out whole as a chess piece's name is.
    static func lanternName(_ paper: LanternPaper, _ animal: LanternAnimal) -> String {
        switch (paper, animal) {
        case (.snow, .dragon): return Localized.text("Snow Dragon")
        case (.snow, .crane): return Localized.text("Snow Crane")
        case (.snow, .hare): return Localized.text("Snow Hare")
        case (.snow, .owl): return Localized.text("Snow Owl")
        case (.snow, .wolf): return Localized.text("Snow Wolf")
        case (.snow, .koi): return Localized.text("Snow Koi")
        case (.indigo, .dragon): return Localized.text("Indigo Dragon")
        case (.indigo, .crane): return Localized.text("Indigo Crane")
        case (.indigo, .hare): return Localized.text("Indigo Hare")
        case (.indigo, .owl): return Localized.text("Indigo Owl")
        case (.indigo, .wolf): return Localized.text("Indigo Wolf")
        case (.indigo, .koi): return Localized.text("Indigo Koi")
        case (.fern, .dragon): return Localized.text("Fern Dragon")
        case (.fern, .crane): return Localized.text("Fern Crane")
        case (.fern, .hare): return Localized.text("Fern Hare")
        case (.fern, .owl): return Localized.text("Fern Owl")
        case (.fern, .wolf): return Localized.text("Fern Wolf")
        case (.fern, .koi): return Localized.text("Fern Koi")
        case (.rose, .dragon): return Localized.text("Rose Dragon")
        case (.rose, .crane): return Localized.text("Rose Crane")
        case (.rose, .hare): return Localized.text("Rose Hare")
        case (.rose, .owl): return Localized.text("Rose Owl")
        case (.rose, .wolf): return Localized.text("Rose Wolf")
        case (.rose, .koi): return Localized.text("Rose Koi")
        }
    }
}
