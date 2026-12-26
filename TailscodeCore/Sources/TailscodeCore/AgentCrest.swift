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
    /// The form its power takes at the effort its chat runs at, which its face's aura wears.
    public let tier: PowerTier
    /// What the person chose for it to wear in place of what is read here (`MarkLooks`).
    public let dress: MarkDress

    public init(
        agent: BrandMark?, name: String, maker: BrandMark?, tier: PowerTier = .rest, dress: MarkDress = .automatic
    ) {
        self.agent = agent
        self.name = name
        self.maker = maker
        self.tier = tier
        self.dress = dress
    }

    /// The letter a program with no mark wears in its place.
    public var initial: String {
        name.first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() } ?? "?"
    }

    /// The face's main character: the house whose model the agent thinks with, so an opencode
    /// running DeepSeek is DeepSeek's whale; the program itself when it is that house's own
    /// (Claude Code thinking with Claude, Codex with GPT) or no house is known. A character the
    /// person chose stands in for either.
    public var hero: BrandMark? {
        if let chosen = dress.hero { return chosen }
        guard let maker else { return agent }
        guard let agent else { return maker }
        return agent.isKin(of: maker) ? agent : maker
    }

    /// The program, standing in the corner of a face whose main character is another house's, or the
    /// decoration the person chose for it.
    public var corner: BrandMark? {
        switch dress.corner {
        case .mark(let chosen): return chosen
        case .none: return nil
        case .automatic: break
        }
        guard let maker, let agent, !agent.isKin(of: maker) else { return nil }
        return agent
    }

    /// The same agent with nothing in its corner, for a face too small to show it.
    var bareheaded: AgentCrest {
        AgentCrest(agent: agent, name: name, maker: maker, tier: tier, dress: MarkDress(hero: dress.hero, corner: .none))
    }

    /// The letter in the corner for a program with no mark of its own beside the house it thinks
    /// with.
    public var cornerInitial: String? {
        dress.corner == .automatic && agent == nil && maker != nil ? initial : nil
    }

    /// Whether the main character is drawn in its own colour; a mark that is one ink by design
    /// (opencode, Goose, Ollama) is drawn in the canvas's ink on a ground of the face's colour.
    public var inksHero: Bool { hero?.hasOwnColour == true }

    /// The face's colour on a canvas: the main character's own, so an opencode running DeepSeek is
    /// DeepSeek's blue and one running GPT is GPT's green, or, for a main character that is one
    /// ink, the corner's, so Ollama's llama under Oh My Pi still wears Pi's mint. Nil leaves the
    /// canvas's ink.
    public func hex(onCanvas canvas: String, isDark: Bool) -> String? {
        if let hero, hero.hasOwnColour { return hero.hex(onCanvas: canvas, isDark: isDark) }
        if let corner, corner.hasOwnColour { return corner.hex(onCanvas: canvas, isDark: isDark) }
        return nil
    }

    public func hex(in palette: Palette) -> String? {
        hex(onCanvas: palette.canvas, isDark: palette.isDark)
    }

    /// The crest of a listed conversation: an agent a server hosts by its id, else the server's own
    /// agent, the model the conversation's chip names, and the effort it reads.
    public static func read(_ entry: SessionEntry) -> AgentCrest {
        let pick = ModelBadge.pick(for: entry)
        return read(
            entry.session, agent: entry.backendType, model: pick.model, providerID: pick.providerID,
            effort: effort(of: entry))
    }

    /// The crest of an open conversation: an agent its server hosts by its id, else the agent the
    /// model it answers with now belongs to, else the server's own agent, powered to the effort it
    /// answers at now.
    public static func read(
        _ session: AgentSession, agent type: AgentType, model: String?, providerID: String?, effort: String? = nil
    ) -> AgentCrest {
        let maker = model.flatMap { BrandMark.maker(id: $0, providerID: providerID) }
        let tier = PowerTier.read(effort: effort)
        if let hosted = session.agentID, !hosted.isEmpty, hosted != type.hostedID {
            let name = session.agentName.flatMap { $0.isEmpty ? nil : $0 } ?? hosted
            return dressed(
                agent: BrandMark.door(hosted), name: name, maker: maker, tier: tier, model: model, providerID: providerID)
        }
        if session.agentID == nil { return read(agent: type, model: model, providerID: providerID, effort: effort) }
        return dressed(
            agent: type.mark, name: type.displayName, maker: maker, tier: tier, model: model, providerID: providerID)
    }

    /// The crest in what the person chose for that model, its maker, its agent or its service.
    static func dressed(
        agent: BrandMark?, name: String, maker: BrandMark?, tier: PowerTier = .rest, model: String? = nil,
        providerID: String? = nil
    ) -> AgentCrest {
        AgentCrest(
            agent: agent, name: name, maker: maker, tier: tier,
            dress: MarkLooks.current.face(model: model, providerID: providerID, maker: maker, agent: agent))
    }

    /// The crest of a chat not begun yet: the agent the model it is aimed at belongs to, else the
    /// server's own, powered to the effort its first message goes out at.
    public static func read(agent type: AgentType, model: String?, providerID: String?, effort: String? = nil) -> AgentCrest {
        let answers = hostedAgent(providerID: providerID) ?? type
        return dressed(
            agent: answers.mark, name: answers.displayName,
            maker: model.flatMap { BrandMark.maker(id: $0, providerID: providerID) },
            tier: PowerTier.read(effort: effort), model: model, providerID: providerID)
    }

    /// The agent a server hosts beside its own that a model is filed under: a chat begun with the
    /// server's agent moves to that agent when one of its models is chosen, before the chat itself
    /// has been listed again with the agent it now runs.
    private static func hostedAgent(providerID: String?) -> AgentType? {
        guard let providerID, !providerID.isEmpty else { return nil }
        return AgentType.allCases.first { $0.hostedID == providerID }
    }

    /// The crest of a bookmarked conversation, which keeps only the server's own agent: no model
    /// was read with it, so no maker's mark is worn.
    public static func read(_ saved: SavedChat) -> AgentCrest {
        dressed(agent: saved.backend.mark, name: saved.backend.displayName, maker: nil)
    }

    /// The icon that stands before the name of the model the agent thinks with, where a list has only the
    /// name: the one its face wears for it, else the one worn by whoever goes by that name.
    public func look(of chip: ModelChip) -> MarkLook? {
        guard let maker else { return MarkLook.maker(id: chip.name) }
        guard let chosen = dress.hero else { return MarkLook.maker(id: chip.name) ?? MarkLook.house(maker) }
        if case .mark(let badge) = dress.corner { return MarkLook(chosen, badge: badge) }
        return MarkLook(chosen)
    }

    /// What a screen reader says for the crest: the program, and the house it thinks with where
    /// that is not the program's own.
    public var spoken: String {
        guard let maker, agent.map({ !$0.isKin(of: maker) }) ?? true else { return name }
        return name + ", " + maker.company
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

    /// The house a program is the own agent of: Claude's for Claude Code, OpenAI's for Codex. A program
    /// that thinks with anybody's models has none.
    var home: BrandMark? {
        guard cast == .workers else { return nil }
        if self == .antigravity { return .gemini }
        return family.map(BrandMark.init(family:))
    }

    private static let google: Set<BrandMark> = [.gemini, .gemma, .antigravity, .vertexAI]

    /// Whether the character has a colour of its own, rather than being one ink on whatever
    /// it stands on.
    public var hasOwnColour: Bool { family != nil || ownHex(isDark: true) != nil }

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

    /// The name of whoever the character stands beside, for a screen reader: their own word, never translated.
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
        case .appleIntelligence: return DeviceChat.agentName
        case .ivoryKing, .ivoryQueen, .ivoryRook, .ivoryBishop, .ivoryKnight, .ivoryPawn,
            .onyxKing, .onyxQueen, .onyxRook, .onyxBishop, .onyxKnight, .onyxPawn,
            .jadeKing, .jadeQueen, .jadeRook, .jadeBishop, .jadeKnight, .jadePawn,
            .rubyKing, .rubyQueen, .rubyRook, .rubyBishop, .rubyKnight, .rubyPawn:
            return AvatarPack.chess.title
        case .starBlackKing, .starBlackQueen, .starBlackRook, .starBlackBishop, .starBlackKnight, .starBlackPawn,
            .starWhiteKing, .starWhiteQueen, .starWhiteRook, .starWhiteBishop, .starWhiteKnight, .starWhitePawn,
            .starRedKing, .starRedQueen, .starRedRook, .starRedBishop, .starRedKnight, .starRedPawn,
            .starGreenKing, .starGreenQueen, .starGreenRook, .starGreenBishop, .starGreenKnight, .starGreenPawn:
            return AvatarPack.starmetal.title
        case .snowDragon, .snowCrane, .snowHare, .snowOwl, .snowWolf, .snowKoi,
            .indigoDragon, .indigoCrane, .indigoHare, .indigoOwl, .indigoWolf, .indigoKoi,
            .fernDragon, .fernCrane, .fernHare, .fernOwl, .fernWolf, .fernKoi,
            .roseDragon, .roseCrane, .roseHare, .roseOwl, .roseWolf, .roseKoi:
            return AvatarPack.lanterns.title
        }
    }
}
