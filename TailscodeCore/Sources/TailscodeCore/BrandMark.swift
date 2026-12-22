import Foundation

/// A company's own mark, for the places a list names a company: the maker of a model, the service
/// a request goes through, the agent that sends it. A name is read; a mark is recognised, and a
/// list of four hundred models is found by eye before it is read at all.
///
/// The marks are the companies' own drawings (`BrandMark+Outlines.swift`), each one outline in one
/// ink. A company whose mark is not here has none: a list draws nothing in its place, never a
/// guess at it.
public enum BrandMark: String, Sendable, CaseIterable, Hashable {
    case claude, anthropic, claudeCode, openAI, codex, gemini, gemma, grok, xAI
    case deepSeek, qwen, kimi, moonshot, zai, meta, mistral, cohere, microsoft, nova
    case miniMax, hunyuan, nvidia, perplexity, liquid, xiaomi, aionLabs, sakana
    case stepFun, upstage, baidu, byteDance, morph, relace, ibm, nous, inception
    case ai21, reka, perceptron, reflection, ling, fireworks
    case openRouter, ollama, openCode, ohMyPi, hermes, goose, copilot, antigravity
    case cursor, kiro, groq, cerebras, together, deepInfra, huggingFace, github
    case cloudflare, vercel, bedrock, vertexAI, novita, nebius

    /// The mark's shape. Empty only for a mark the outlines file has lost, which a test refuses.
    public var outline: BrandOutline { Self.outlines[self] ?? BrandOutline(steps: []) }

    private static let outlines: [BrandMark: BrandOutline] = drawn.mapValues(BrandOutline.init(drawn:))

    /// The model family whose hue the mark wears, where the app already gave the house one: a
    /// house is one colour wherever it is named, on a pill, a row or its mark.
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

    /// The company's own colour for a mark no family speaks for, or nothing for a company whose
    /// mark is one ink on whatever it stands on (Ollama, opencode, GitHub), which wears the
    /// page's ink.
    var brandHex: String? {
        switch self {
        case .nova: return "#ff6200"
        case .hunyuan: return "#0055e9"
        case .nvidia: return "#74b71b"
        case .perplexity: return "#22b8cd"
        case .sakana: return "#e10600"
        case .stepFun: return "#01a9ff"
        case .upstage: return "#805dfa"
        case .baidu: return "#2932e1"
        case .byteDance: return "#3c8cff"
        case .morph: return "#99d52a"
        case .ling: return "#144dff"
        case .fireworks: return "#5019c5"
        case .openRouter: return "#6467f2"
        case .ohMyPi: return "#2ab6a3"
        case .kiro: return "#9046ff"
        case .cerebras: return "#f15a29"
        case .together: return "#ef2cc1"
        case .deepInfra: return "#5699db"
        case .huggingFace: return "#ff9d0b"
        case .cloudflare: return "#f38020"
        case .bedrock: return "#6350fb"
        case .vertexAI: return "#4285f4"
        case .novita: return "#23d57c"
        default: return nil
        }
    }

    /// The colour the mark is drawn in on a canvas, held to the contrast every other fact on that
    /// canvas keeps, or nil where the mark wears the canvas's own ink.
    public func hex(onCanvas canvas: String, isDark: Bool) -> String? {
        if let family { return ModelTint.hex(family, onCanvas: canvas, isDark: isDark) }
        return brandHex.map { Contrast.adjusted($0, on: canvas, ratio: Contrast.readable) ?? $0 }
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

    /// Reads the words `scripts/brand-marks.py` writes: a letter, then the numbers it takes. A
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
