extension BrandMark {
    /// What the character is, as a person would call it: the picker's word for it.
    public var character: String {
        switch self {
        case .ivoryKing, .ivoryQueen, .ivoryRook, .ivoryBishop, .ivoryKnight, .ivoryPawn,
            .onyxKing, .onyxQueen, .onyxRook, .onyxBishop, .onyxKnight, .onyxPawn,
            .jadeKing, .jadeQueen, .jadeRook, .jadeBishop, .jadeKnight, .jadePawn,
            .rubyKing, .rubyQueen, .rubyRook, .rubyBishop, .rubyKnight, .rubyPawn,
            .starBlackKing, .starBlackQueen, .starBlackRook, .starBlackBishop, .starBlackKnight, .starBlackPawn,
            .starWhiteKing, .starWhiteQueen, .starWhiteRook, .starWhiteBishop, .starWhiteKnight, .starWhitePawn,
            .starRedKing, .starRedQueen, .starRedRook, .starRedBishop, .starRedKnight, .starRedPawn,
            .starGreenKing, .starGreenQueen, .starGreenRook, .starGreenBishop, .starGreenKnight, .starGreenPawn:
            return chess.map { Self.chessName($0.army, $0.piece) } ?? ""
        case .snowDragon, .snowCrane, .snowHare, .snowOwl, .snowWolf, .snowKoi,
            .indigoDragon, .indigoCrane, .indigoHare, .indigoOwl, .indigoWolf, .indigoKoi,
            .fernDragon, .fernCrane, .fernHare, .fernOwl, .fernWolf, .fernKoi,
            .roseDragon, .roseCrane, .roseHare, .roseOwl, .roseWolf, .roseKoi:
            return lantern.map { Self.lanternName($0.paper, $0.animal) } ?? ""
        case .claude: return Localized.text("Moth")
        case .anthropic: return Localized.text("Badger")
        case .openAI: return Localized.text("Stag")
        case .gemini: return Localized.text("Koala")
        case .gemma: return Localized.text("Mouse")
        case .grok: return Localized.text("Raven")
        case .xAI: return Localized.text("Bat")
        case .deepSeek: return Localized.text("Snail")
        case .qwen: return Localized.text("Beetle")
        case .kimi: return Localized.text("Frog")
        case .moonshot: return Localized.text("Hedgehog")
        case .zai: return Localized.text("Walrus")
        case .meta: return Localized.text("Turtle")
        case .mistral: return Localized.text("Ram")
        case .cohere: return Localized.text("Hippo")
        case .microsoft: return Localized.text("Beaver")
        case .nova: return Localized.text("Dragonfly")
        case .miniMax: return Localized.text("Caterpillar")
        case .hunyuan: return Localized.text("Lion")
        case .nvidia: return Localized.text("Rhino")
        case .perplexity: return Localized.text("Raccoon")
        case .liquid: return Localized.text("Jellyfish")
        case .xiaomi: return Localized.text("Boar")
        case .aionLabs: return Localized.text("Sloth")
        case .sakana: return Localized.text("Toucan")
        case .stepFun: return Localized.text("Squirrel")
        case .upstage: return Localized.text("Giraffe")
        case .baidu: return Localized.text("Manta Ray")
        case .byteDance: return Localized.text("Chick")
        case .morph: return Localized.text("Nautilus")
        case .relace: return Localized.text("Spider")
        case .ibm: return Localized.text("Bison")
        case .nous: return Localized.text("Goat")
        case .inception: return Localized.text("Pufferfish")
        case .ai21: return Localized.text("Mantis")
        case .reka: return Localized.text("Anglerfish")
        case .perceptron: return Localized.text("Ant")
        case .reflection: return Localized.text("Seal")
        case .ling: return Localized.text("Rooster")
        case .appleIntelligence: return Localized.text("Joey")
        case .claudeCode: return Localized.text("Miner")
        case .codex: return Localized.text("Knight")
        case .openCode: return Localized.text("Diver")
        case .ohMyPi: return Localized.text("Viking")
        case .hermes: return Localized.text("Wizard")
        case .goose: return Localized.text("Chef")
        case .copilot: return Localized.text("Ninja")
        case .antigravity: return Localized.text("Farmer")
        case .cursor: return Localized.text("Robot")
        case .kiro: return Localized.text("Jester")
        case .openRouter: return Localized.text("Lighthouse")
        case .ollama: return Localized.text("Kettle")
        case .groq: return Localized.text("Volcano")
        case .cerebras: return Localized.text("Castle")
        case .together: return Localized.text("Igloo")
        case .deepInfra: return Localized.text("Submarine")
        case .huggingFace: return Localized.text("Mailbox")
        case .github: return Localized.text("Treasure Chest")
        case .cloudflare: return Localized.text("Hot-Air Balloon")
        case .vercel: return Localized.text("Alarm Clock")
        case .bedrock: return Localized.text("Wishing Well")
        case .vertexAI: return Localized.text("Flying Saucer")
        case .novita: return Localized.text("Lantern")
        case .nebius: return Localized.text("Barrel")
        case .fireworks: return Localized.text("Bell")
        }
    }

    /// The kinds of character: whoever makes models is a creature, whatever runs them is a worker and
    /// whichever service they come through is a place. After them comes one kind for every pack.
    public enum Cast: Int, Sendable, CaseIterable {
        case creatures
        case workers
        case places
        case chess
        case starmetal
        case lanterns

        public var title: String {
            switch self {
            case .creatures: return Localized.text("Creatures")
            case .workers: return Localized.text("Workers")
            case .places: return Localized.text("Places")
            case .chess: return AvatarPack.chess.title
            case .starmetal: return AvatarPack.starmetal.title
            case .lanterns: return AvatarPack.lanterns.title
            }
        }

        public var marks: [BrandMark] { Self.sorted[self] ?? [] }

        private static let sorted: [Cast: [BrandMark]] = Dictionary(grouping: BrandMark.allCases, by: \.cast)
    }

    public var cast: Cast {
        switch pack {
        case .chess: return .chess
        case .starmetal: return .starmetal
        case .lanterns: return .lanterns
        case nil: break
        }
        switch self {
        case .claudeCode, .codex, .openCode, .ohMyPi, .hermes, .goose, .copilot, .antigravity, .cursor,
            .kiro: return .workers
        case .openRouter, .ollama, .groq, .cerebras, .together, .deepInfra, .huggingFace, .github, .cloudflare,
            .vercel, .bedrock, .vertexAI, .novita, .nebius, .fireworks: return .places
        default: return .creatures
        }
    }
}
