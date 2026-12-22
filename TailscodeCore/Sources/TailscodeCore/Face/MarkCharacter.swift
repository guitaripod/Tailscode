import Foundation

/// How a company's mark comes alive, read off its own drawing: which runs are its eyes, which of
/// its pieces move and how, what part of it bends, and what it does that no other mark does.
/// Every mark has an entry, so a mark added to the outlines refuses to build until someone decides
/// what it does.
struct MarkCharacter: Sendable {
    /// How a mark's own pieces move, each in its turn; `nil` lists every piece that stands alone.
    enum Pieces: Sendable {
        case none
        /// Hop one after another, a wave running through them.
        case hop([Int]?)
        /// Slide side to side, each a beat behind the last.
        case slide([Int]?)
        /// Rise and fall from their feet like a meter's bars.
        case levels([Int]?)
        /// Swell outward from the mark's middle in rings.
        case ripple([Int]?)
        /// Breathe, each on its own breath.
        case breathe([Int]?)
        /// Spread from the middle and gather back.
        case spread([Int]?)
        /// Turn about the middle, each at its own rate and way round.
        case spinEach([Int]?)
        /// Circle a little orbit of its own.
        case orbit(Int)
        /// Wave from the end nearest the middle, like a hand.
        case wave([Int])
    }

    /// How the whole drawing bends.
    enum Warp: Sendable {
        case none
        /// Points far from the middle reach out and in, a swell running round `count` times.
        case rays(Int)
        /// Everything beyond `pivot` toward `toward` swings about it, the further the more.
        case tail(pivot: (Double, Double), toward: (Double, Double), span: Double, reach: Double)
        /// A wave runs along it side to side.
        case flow(Double)
        /// Its height swells and shrinks in a wave running across it.
        case wave(Double)
        /// It wobbles like a jelly, `count` lobes round.
        case jelly(Int)
        /// What stands above `above` twitches about two pivots, left and right, like ears.
        case ears(left: (Double, Double), right: (Double, Double), above: Double)
        /// What lies past `from` sways, downward like a ghost's hem or upward like hair.
        case sway(from: Double, down: Bool)
    }

    var eyes: [[Int]] = []
    var reach = 0.45
    var spin = 0.0
    var pieces: Pieces = .none
    var warp: Warp = .none
    /// A prompt in the mark: a chevron that steps forward as it works, and a cursor that blinks.
    var prompt: (chevron: Int, cursor: Int)?
    /// Where water spouts from while it works or is done.
    var spout: (Double, Double)?
    /// Whether little stars twinkle round it.
    var twinkle = false
    /// Where a mark with no eyes in its own drawing wears a drawn pair, when the place its
    /// bounds suggest is wrong for it; `.none` for a mark that keeps a face of its own.
    var gaze: Gaze = .drawn(nil)

    /// How a mark looks out at the person.
    enum Gaze: Sendable {
        /// Through the eyes its outline already has, or its prompt.
        case none
        /// Through a pair of eyes drawn on its body, at `spot` or where its bounds put them.
        case drawn(EyeSpot?)
    }

    /// Where drawn eyes stand, in the mark's own units: the point between them, how far apart
    /// their middles are, and each eye's radius.
    struct EyeSpot: Sendable {
        var x: Double, y: Double, gap: Double, size: Double
    }

    /// The drawn eyes a mark wears, or nil for one that looks out through its own.
    func spot(on anatomy: MarkAnatomy) -> EyeSpot? {
        guard eyes.isEmpty, prompt == nil, case .drawn(let tuned) = gaze else { return nil }
        if let tuned { return tuned }
        let w = anatomy.maxX - anatomy.minX, h = anatomy.maxY - anatomy.minY
        let size = min(2.6, max(1.7, 0.13 * min(w, h)))
        return EyeSpot(
            x: anatomy.cx, y: anatomy.cy - 0.06 * h, gap: min(6.6, max(4.6, 0.3 * w)), size: size)
    }

    static func of(_ mark: BrandMark) -> MarkCharacter { table[mark] ?? MarkCharacter() }

    private static let table: [BrandMark: MarkCharacter] = Dictionary(uniqueKeysWithValues: BrandMark.allCases.map { ($0, made($0)) })

    private static func made(_ mark: BrandMark) -> MarkCharacter {
        var c = MarkCharacter()
        switch mark {
        case .claude:
            c.warp = .rays(3)
            c.spin = 1
        case .anthropic, .xAI, .xiaomi, .ai21, .reka, .nebius:
            c.pieces = .hop(nil)
        case .claudeCode:
            c.eyes = [[1], [2]]
            c.reach = 0.5
        case .openAI:
            c.spin = 1
            c.warp = .jelly(3)
        case .codex:
            c.prompt = (1, 2)
            c.warp = .jelly(2)
        case .gemini:
            c.warp = .rays(4)
            c.spin = 0.3
            c.twinkle = true
        case .gemma:
            c.warp = .rays(4)
            c.spin = 0.4
            c.twinkle = true
        case .grok:
            c.spin = 0.8
        case .deepSeek:
            c.eyes = [[3, 2]]
            c.reach = 0.35
            c.warp = .tail(pivot: (18.3, 10.2), toward: (0.55, -0.83), span: 2.6, reach: 0.32)
            c.spout = (11.6, 4.2)
        case .qwen, .ling, .hunyuan:
            c.spin = 1
        case .kimi:
            c.pieces = .orbit(0)
        case .moonshot, .zai, .upstage, .ibm:
            c.pieces = .slide(nil)
        case .meta:
            c.warp = .wave(0.55)
            c.gaze = .drawn(EyeSpot(x: 11.6, y: 11.6, gap: 11, size: 2.5))
        case .mistral:
            c.warp = .flow(0.7)
            c.gaze = .drawn(EyeSpot(x: 12, y: 10.4, gap: 7, size: 2.3))
        case .cohere:
            c.pieces = .breathe(nil)
        case .microsoft:
            c.pieces = .hop([0, 1, 3, 2])
        case .nova:
            c.pieces = .spread(nil)
            c.spin = 0.5
        case .miniMax:
            c.warp = .wave(0.9)
        case .nvidia:
            c.eyes = [[0]]
            c.reach = 0.4
            c.warp = .jelly(2)
        case .novita, .groq:
            c.warp = .jelly(2)
        case .perplexity:
            c.spin = 0.7
            c.pieces = .spread(nil)
        case .liquid:
            c.pieces = .breathe(nil)
            c.warp = .jelly(2)
        case .aionLabs:
            c.warp = .sway(from: 20, down: false)
        case .sakana:
            c.warp = .tail(pivot: (9, 12), toward: (-1, 0), span: 4, reach: 0.22)
        case .stepFun:
            c.pieces = .ripple([1, 2, 3, 4, 5])
        case .baidu:
            c.pieces = .hop([5, 7, 6, 4])
        case .byteDance:
            c.pieces = .levels(nil)
        case .morph:
            c.warp = .jelly(3)
        case .relace:
            c.pieces = .breathe([3])
        case .nous, .hermes:
            c.warp = .sway(from: 16, down: false)
        case .inception, .fireworks:
            c.pieces = .spread(nil)
        case .perceptron:
            c.warp = .flow(0.8)
        case .reflection:
            c.eyes = [[1, 2], [0]]
            c.reach = 0.8
        case .openRouter:
            c.eyes = [[1]]
            c.reach = 1.1
        case .ollama:
            c.eyes = [[4], [5]]
            c.reach = 0.35
            c.warp = .ears(left: (7.5, 7.2), right: (16.6, 7.2), above: 7.4)
        case .openCode:
            c.eyes = [[1]]
            c.reach = 1
        case .ohMyPi:
            c.eyes = [[4], [5]]
            c.reach = 0.2
        case .goose:
            c.warp = .tail(pivot: (11.5, 11), toward: (-0.7, -0.7), span: 4, reach: 0.3)
        case .copilot:
            c.eyes = [[2], [3]]
            c.reach = 0.35
        case .antigravity:
            c.warp = .jelly(2)
        case .cursor:
            c.spin = 0.5
        case .kiro:
            c.eyes = [[1], [2]]
            c.reach = 0.4
            c.warp = .sway(from: 14, down: true)
        case .cerebras:
            c.pieces = .spinEach(nil)
        case .together:
            c.spin = 1.2
        case .deepInfra, .vertexAI:
            c.pieces = .ripple(nil)
        case .huggingFace:
            c.eyes = [[8], [7]]
            c.reach = 0.3
            c.pieces = .wave([1, 2])
        case .github:
            c.warp = .tail(pivot: (8.5, 17), toward: (-0.7, 0.7), span: 2.5, reach: 0.3)
        case .cloudflare:
            c.warp = .flow(0.4)
        case .vercel:
            c.spin = 0.6
        case .bedrock:
            c.pieces = .ripple([5, 4, 3, 2])
        }
        return c
    }
}
