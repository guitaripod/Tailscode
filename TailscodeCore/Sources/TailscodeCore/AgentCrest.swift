import CodingAgentKit
import Foundation

/// Who an agent is, read from the obvious facts about it and nothing else: the program it is
/// (Claude Code, Codex, opencode, Hermes…) by that program's own mark, the company whose model it
/// thinks with by theirs, and one colour for the pair. A board row, an ask, an ending and a peek
/// wear it on every desk, so the same agent looks like itself wherever it stands, and two agents
/// that are different programs or think with different houses' models never look alike.
public struct AgentCrest: Sendable, Hashable {
    /// The program's own mark; nil for a program whose mark is not here, which wears its initial.
    public let agent: BrandMark?
    /// The program's name as it calls itself.
    public let name: String
    /// The mark of the company that made the model, when anyone here can place it.
    public let maker: BrandMark?

    public init(agent: BrandMark?, name: String, maker: BrandMark?) {
        self.agent = agent
        self.name = name
        self.maker = maker
    }

    /// The letter a program with no mark wears in its place.
    public var initial: String {
        name.first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() } ?? "?"
    }

    /// The maker's mark worth showing beside the program's: none when the program belongs to the
    /// house whose model it runs (Claude Code thinking with Claude, Codex with GPT), because the
    /// face already says so.
    public var mind: BrandMark? {
        guard let maker else { return nil }
        guard let agent else { return maker }
        return agent.isKin(of: maker) ? nil : maker
    }

    /// Whether the program's mark is drawn in the crest's colour; a mark that is one ink by design
    /// (opencode, Goose) is drawn in the canvas's ink on a ground of the crest's colour.
    public var inksAgent: Bool { agent?.hasOwnColour == true }

    /// The crest's colour on a canvas: the program's own, or, for a program whose mark is one ink,
    /// the colour of the house whose model it thinks with, so an opencode running DeepSeek is
    /// DeepSeek's blue and one running GPT is GPT's green. Nil leaves the canvas's ink.
    public func hex(onCanvas canvas: String, isDark: Bool) -> String? {
        if let agent, agent.hasOwnColour { return agent.hex(onCanvas: canvas, isDark: isDark) }
        return maker?.hex(onCanvas: canvas, isDark: isDark)
    }

    public func hex(in palette: Palette) -> String? {
        hex(onCanvas: palette.canvas, isDark: palette.isDark)
    }

    /// The crest of a listed conversation: an agent a server hosts by its id, else the server's own
    /// agent, and the model the conversation's chip names.
    public static func read(_ entry: SessionEntry) -> AgentCrest {
        let session = entry.session
        let pick = ModelBadge.pick(for: entry)
        let maker = pick.model.flatMap { BrandMark.maker(id: $0, providerID: pick.providerID) }
        guard let hosted = session.agentID, !hosted.isEmpty, hosted != entry.backendType.hostedID else {
            return AgentCrest(agent: entry.backendType.mark, name: entry.backendType.displayName, maker: maker)
        }
        let name = session.agentName.flatMap { $0.isEmpty ? nil : $0 } ?? hosted
        return AgentCrest(agent: BrandMark.door(hosted), name: name, maker: maker)
    }

    /// The crest of a bookmarked conversation, which keeps only the server's own agent: no model
    /// was read with it, so no maker's mark is worn.
    public static func read(_ saved: SavedChat) -> AgentCrest {
        AgentCrest(agent: saved.backend.mark, name: saved.backend.displayName, maker: nil)
    }

    /// What a screen reader says for the crest: the program, and the house it thinks with where
    /// that is not the program's own.
    public var spoken: String {
        guard let mind = mind?.company else { return name }
        return name + ", " + mind
    }
}

extension AgentType {
    /// The program's own mark, the one its chats wear on the board.
    public var mark: BrandMark {
        switch self {
        case .claudeCode: return .claudeCode
        case .openCode: return .openCode
        case .omp: return .ohMyPi
        }
    }
}

extension BrandMark {
    /// Whether two marks are one house's: the same mark, a house and its own agent (Claude and
    /// Claude Code, OpenAI and Codex, Moonshot and Kimi), or Google's.
    public func isKin(of other: BrandMark) -> Bool {
        if self == other { return true }
        if let family, family == other.family { return true }
        return Self.google.contains(self) && Self.google.contains(other)
    }

    private static let google: Set<BrandMark> = [.gemini, .gemma, .antigravity, .vertexAI]

    /// Whether the company's mark has a colour of its own, rather than being one ink on whatever
    /// it stands on.
    public var hasOwnColour: Bool { family != nil || brandHex != nil }

    /// The house a model family belongs to, by that house's mark.
    public init(family: ModelTint.Family) {
        switch family {
        case .fable, .opus, .sonnet, .haiku: self = .claude
        case .gpt: self = .openAI
        case .gemini: self = .gemini
        case .gemma: self = .gemma
        case .grok: self = .grok
        case .qwen: self = .qwen
        case .deepseek: self = .deepSeek
        case .llama: self = .meta
        case .mistral: self = .mistral
        case .glm: self = .zai
        case .kimi: self = .kimi
        case .minimax: self = .miniMax
        case .phi: self = .microsoft
        case .command: self = .cohere
        }
    }

    /// The company's name, for a screen reader; a brand's own word, never translated.
    public var company: String {
        switch self {
        case .claude: return "Claude"
        case .anthropic: return "Anthropic"
        case .claudeCode: return "Claude Code"
        case .openAI: return "OpenAI"
        case .codex: return "Codex"
        case .gemini: return "Gemini"
        case .gemma: return "Gemma"
        case .grok: return "Grok"
        case .xAI: return "xAI"
        case .deepSeek: return "DeepSeek"
        case .qwen: return "Qwen"
        case .kimi: return "Kimi"
        case .moonshot: return "Moonshot"
        case .zai: return "Z.ai"
        case .meta: return "Meta"
        case .mistral: return "Mistral"
        case .cohere: return "Cohere"
        case .microsoft: return "Microsoft"
        case .nova: return "Amazon Nova"
        case .miniMax: return "MiniMax"
        case .hunyuan: return "Hunyuan"
        case .nvidia: return "NVIDIA"
        case .perplexity: return "Perplexity"
        case .liquid: return "Liquid"
        case .xiaomi: return "Xiaomi"
        case .aionLabs: return "Aion Labs"
        case .sakana: return "Sakana"
        case .stepFun: return "StepFun"
        case .upstage: return "Upstage"
        case .baidu: return "Baidu"
        case .byteDance: return "ByteDance"
        case .morph: return "Morph"
        case .relace: return "Relace"
        case .ibm: return "IBM"
        case .nous: return "Nous"
        case .inception: return "Inception"
        case .ai21: return "AI21"
        case .reka: return "Reka"
        case .perceptron: return "Perceptron"
        case .reflection: return "Reflection"
        case .ling: return "Ling"
        case .fireworks: return "Fireworks"
        case .openRouter: return "OpenRouter"
        case .ollama: return "Ollama"
        case .openCode: return "opencode"
        case .ohMyPi: return "Oh My Pi"
        case .hermes: return "Hermes"
        case .goose: return "Goose"
        case .copilot: return "Copilot"
        case .antigravity: return "Antigravity"
        case .cursor: return "Cursor"
        case .kiro: return "Kiro"
        case .groq: return "Groq"
        case .cerebras: return "Cerebras"
        case .together: return "Together"
        case .deepInfra: return "DeepInfra"
        case .huggingFace: return "Hugging Face"
        case .github: return "GitHub"
        case .cloudflare: return "Cloudflare"
        case .vercel: return "Vercel"
        case .bedrock: return "Bedrock"
        case .vertexAI: return "Vertex AI"
        case .novita: return "Novita"
        case .nebius: return "Nebius"
        }
    }
}
