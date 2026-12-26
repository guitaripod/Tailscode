import Foundation

/// The character that stands beside a name: the maker of a model, the service a request goes
/// through, the agent that sends it. A name is read; a character is recognised, and a list of four
/// hundred models is found by eye before it is read at all.
///
/// Every one is the app's own drawing (`BrandMark+Outlines.swift`, from `scripts/cast`), one outline
/// in one ink, and none is a company's: whoever makes models is a creature, whatever runs them is a
/// worker and whichever service they come through is a place, so the shape says which of the three a
/// row is naming. Beside them stand the avatars of the packs (`AvatarPack`), who are no house's. No logo, letter, mascot or colour of a company is drawn or alluded to, and none may
/// be added. A name with no character here has none: a list draws nothing in its place.
public enum BrandMark: String, Sendable, CaseIterable, Hashable {
    case claude, anthropic, claudeCode, openAI, codex, gemini, gemma, grok, xAI
    case deepSeek, qwen, kimi, moonshot, zai, meta, mistral, cohere, microsoft, nova
    case miniMax, hunyuan, nvidia, perplexity, liquid, xiaomi, aionLabs, sakana
    case stepFun, upstage, baidu, byteDance, morph, relace, ibm, nous, inception
    case ai21, reka, perceptron, reflection, ling, fireworks
    case openRouter, ollama, openCode, ohMyPi, hermes, goose, copilot, antigravity
    case cursor, kiro, groq, cerebras, together, deepInfra, huggingFace, github
    case cloudflare, vercel, bedrock, vertexAI, novita, nebius, appleIntelligence

    /// The pieces of the chess set (`AvatarPack.chess`), who are nobody's until a person gives them away.
    case ivoryKing, ivoryQueen, ivoryRook, ivoryBishop, ivoryKnight, ivoryPawn
    case onyxKing, onyxQueen, onyxRook, onyxBishop, onyxKnight, onyxPawn
    case jadeKing, jadeQueen, jadeRook, jadeBishop, jadeKnight, jadePawn
    case rubyKing, rubyQueen, rubyRook, rubyBishop, rubyKnight, rubyPawn

    /// The pieces of the star metal set (`AvatarPack.starmetal`), who have light in them and no face.
    case starBlackKing, starBlackQueen, starBlackRook, starBlackBishop, starBlackKnight, starBlackPawn
    case starWhiteKing, starWhiteQueen, starWhiteRook, starWhiteBishop, starWhiteKnight, starWhitePawn
    case starRedKing, starRedQueen, starRedRook, starRedBishop, starRedKnight, starRedPawn
    case starGreenKing, starGreenQueen, starGreenRook, starGreenBishop, starGreenKnight, starGreenPawn

    /// The origami lanterns (`AvatarPack.lanterns`), who have a lamp in them and no face.
    case snowDragon, snowCrane, snowHare, snowOwl, snowWolf, snowKoi
    case indigoDragon, indigoCrane, indigoHare, indigoOwl, indigoWolf, indigoKoi
    case fernDragon, fernCrane, fernHare, fernOwl, fernWolf, fernKoi
    case roseDragon, roseCrane, roseHare, roseOwl, roseWolf, roseKoi

    /// The character's shape. Empty only for one the outlines file has lost, which a test refuses.
    public var outline: BrandOutline { Self.outlines[self] ?? BrandOutline(steps: []) }

    private static let outlines: [BrandMark: BrandOutline] = drawn.mapValues(BrandOutline.init(drawn:))

    /// The model family whose hue the character wears, where the app already gave the maker one: a
    /// maker is one colour wherever it is named, on a pill, a row or its character.
    public var family: ModelTint.Family? {
        switch self {
        case .claude, .anthropic, .claudeCode: return .fable
        case .openAI, .codex: return .gpt
        case .gemini: return .gemini
        case .gemma: return .gemma
        case .grok, .xAI: return .grok
        case .deepSeek: return .deepseek
        case .qwen: return .qwen
        case .kimi, .moonshot: return .kimi
        case .zai: return .glm
        case .meta: return .llama
        case .mistral: return .mistral
        case .cohere: return .command
        case .microsoft: return .phi
        case .miniMax: return .minimax
        default: return nil
        }
    }

    /// The character's own colour where no family speaks for it, or nothing for one drawn in the
    /// page's ink (the kettle, the diver, the chest). The colours are the characters' and never a
    /// company's: a beacon's red, a bell's green bronze, ice for the igloo. They keep clear of the
    /// fire a character stands in the way the families' do (`ModelTint.authoredHex`).
    func ownHex(isDark: Bool) -> String? {
        if let chess { return chess.army.hex(isDark: isDark) }
        if let lantern { return lantern.paper.hex(isDark: isDark) }
        switch self {
        case .nova: return isDark ? "#74fefd" : "#4fd1e8"
        case .hunyuan: return "#ee6420"
        case .nvidia: return isDark ? "#e3e9f3" : "#a9b4c6"
        case .perplexity: return isDark ? "#e4d6ff" : "#b7a7d9"
        case .sakana: return "#ff5a2b"
        case .stepFun: return "#f2592f"
        case .upstage: return isDark ? "#fff0cf" : "#e6b566"
        case .baidu: return isDark ? "#b7f0fb" : "#6fb1d1"
        case .byteDance: return isDark ? "#fffbd6" : "#ffd84d"
        case .morph: return "#ff9db8"
        case .ling: return "#ff4534"
        case .fireworks: return "#8ff8cc"
        case .openRouter: return "#ff5d55"
        case .ohMyPi: return "#b06cff"
        case .kiro: return "#ff4fc3"
        case .cerebras: return isDark ? "#e6e6fb" : "#a3aec2"
        case .together: return isDark ? "#c8f4ff" : "#9edcf5"
        case .deepInfra: return "#ff6a3a"
        case .huggingFace: return "#ff4a36"
        case .cloudflare: return "#f25dea"
        case .vercel: return "#5ef2b0"
        case .bedrock: return isDark ? "#d0f8d8" : "#c9b08f"
        case .vertexAI: return isDark ? "#7ef25a" : "#8be36b"
        case .novita: return "#ff5440"
        case .appleIntelligence: return isDark ? "#ffe3c4" : "#e6b27c"
        default: return nil
        }
    }

    /// The colour the mark is drawn in on a canvas, held to the contrast every other fact on that
    /// canvas keeps, or nil where the mark wears the canvas's own ink.
    public func hex(onCanvas canvas: String, isDark: Bool) -> String? {
        if let family { return ModelTint.hex(family, onCanvas: canvas, isDark: isDark) }
        return ownHex(isDark: isDark).map { Contrast.adjusted($0, on: canvas, ratio: Contrast.readable) ?? $0 }
    }

    public func hex(in palette: Palette) -> String? {
        hex(onCanvas: palette.canvas, isDark: palette.isDark)
    }
}

/// A mark's shape: moves, lines, cubic curves and closes in a square `box` units a side, filled by
/// the even-odd rule. Every client draws it with the path its own toolkit has.
public struct BrandOutline: Sendable, Equatable {
    public enum Step: Sendable, Equatable {
        case move(x: Double, y: Double)
        case line(x: Double, y: Double)
        case curve(x1: Double, y1: Double, x2: Double, y2: Double, x: Double, y: Double)
        case close
    }

    public static let box = 24.0

    public let steps: [Step]

    public init(steps: [Step]) { self.steps = steps }

    /// Whether this is `other` with no point of it moved as far as `distance` along either axis.
    func isNear(_ other: BrandOutline, within distance: Double) -> Bool {
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < distance }
        guard steps.count == other.steps.count else { return false }
        return zip(steps, other.steps).allSatisfy { mine, theirs in
            switch (mine, theirs) {
            case (.move(let x, let y), .move(let u, let v)), (.line(let x, let y), .line(let u, let v)):
                return near(x, u) && near(y, v)
            case (.curve(let x1, let y1, let x2, let y2, let x, let y), .curve(let u1, let v1, let u2, let v2, let u, let v)):
                return near(x, u) && near(y, v) && near(x1, u1) && near(y1, v1) && near(x2, u2) && near(y2, v2)
            case (.close, .close):
                return true
            default:
                return false
            }
        }
    }

    /// Reads the words `scripts/cast/write.py` writes: a letter, then the numbers it takes. A
    /// word that is neither ends the reading, so a damaged outline draws short and never wrong.
    init(drawn: String) {
        var steps: [Step] = []
        var words = drawn.split(separator: " ")[...]
        func numbers(_ count: Int) -> [Double]? {
            guard words.count >= count else { return nil }
            let values = words.prefix(count).compactMap { Double($0) }
            words = words.dropFirst(count)
            return values.count == count ? values : nil
        }
        reading: while let letter = words.popFirst() {
            switch letter {
            case "M":
                guard let v = numbers(2) else { break reading }
                steps.append(.move(x: v[0], y: v[1]))
            case "L":
                guard let v = numbers(2) else { break reading }
                steps.append(.line(x: v[0], y: v[1]))
            case "C":
                guard let v = numbers(6) else { break reading }
                steps.append(.curve(x1: v[0], y1: v[1], x2: v[2], y2: v[3], x: v[4], y: v[5]))
            case "Z":
                steps.append(.close)
            default:
                break reading
            }
        }
        self.steps = steps
    }
}
