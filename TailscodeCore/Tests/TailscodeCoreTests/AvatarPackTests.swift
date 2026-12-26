import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Avatar packs")
struct AvatarPackTests {
    private func look(_ looks: MarkLooks, _ id: String, name: String? = nil) -> BrandMark? {
        looks.model(id: id, name: name, providerID: nil, maker: BrandMark.maker(id: id, name: name))?.mark
    }

    private func wearing(_ pack: AvatarPack) -> MarkLooks {
        var looks = MarkLooks()
        looks.pack = pack
        return looks
    }

    @Test("a pack is whole: every avatar is in it once, is nobody's own and stands on a shelf")
    func whole() {
        for pack in AvatarPack.allCases {
            #expect(Set(pack.avatars).count == pack.avatars.count && !pack.avatars.isEmpty)
            #expect(pack.avatars.allSatisfy { $0.pack == pack })
            #expect(Set(pack.cover).count == 6 && pack.cover.allSatisfy(pack.avatars.contains))
            #expect(pack.shelves.allSatisfy { !$0.title.isEmpty && !$0.avatars.isEmpty })
        }
        #expect(BrandMark.allCases.filter { $0.pack != nil }.count == AvatarPack.allCases.map(\.avatars.count).reduce(0, +))
        #expect(AvatarPack.allCases.allSatisfy { $0.avatars.count == 24 })
        #expect(Set(AvatarPack.starmetal.avatars + AvatarPack.lanterns.avatars) == BrandMark.faceless)
        #expect(MarkSlot.shelves("chess masters").flatMap(\.marks) == AvatarPack.chess.avatars)
        #expect(MarkSlot.shelves("starmetal").flatMap(\.marks) == AvatarPack.starmetal.avatars)
        #expect(MarkSlot.shelves("origami lanterns").flatMap(\.marks) == AvatarPack.lanterns.avatars)
    }

    @Test("the piece says how strong a model is and the stone whose it is", arguments: [
        ("claude-fable-5-2", BrandMark.ivoryKing), ("claude-opus-5-6", .ivoryQueen), ("opus", .ivoryQueen),
        ("claude-sonnet-5-6[1m]", .ivoryRook), ("claude-haiku-5-5", .ivoryPawn), ("gpt-6", .onyxQueen),
        ("gpt-5.1-codex", .onyxKnight), ("gpt-5.1-codex-mini", .onyxPawn), ("o3", .onyxBishop), ("gemini-3-pro", .jadeKing),
        ("gemini-3-flash", .jadeRook), ("deepseek-reasoner", .jadeBishop), ("grok-5", .rubyQueen), ("grok-5-fast", .rubyRook),
        ("qwen3-coder-30b-a3b", .rubyKnight), ("qwen3:8b", .rubyPawn), ("qwen3.8-27b", .rubyQueen), ("glm-5-air", .onyxRook),
    ])
    func ranks(_ id: String, _ piece: BrandMark) { #expect(look(wearing(.chess), id) == piece, "\(id)") }

    @Test("in star metal the piece is the same and the light says whose it is", arguments: [
        ("claude-fable-5-2", BrandMark.starBlackKing), ("claude-haiku-5-5", .starBlackPawn), ("gpt-6", .starWhiteQueen),
        ("gemini-3-flash", .starGreenRook), ("qwen3-coder-30b-a3b", .starRedKnight), ("deepseek-reasoner", .starGreenBishop),
    ])
    func forged(_ id: String, _ piece: BrandMark) {
        #expect(look(wearing(.starmetal), id) == piece, "\(id)")
        #expect(look(wearing(.starmetal), id)?.chess?.piece == look(wearing(.chess), id)?.chess?.piece)
    }

    @Test("folded, the animal says how strong a model is and the paper whose it is", arguments: [
        ("claude-fable-5-2", BrandMark.snowDragon), ("claude-opus-5-6", .snowCrane), ("claude-sonnet-5-6[1m]", .snowHare), ("claude-haiku-5-5", .snowKoi),
        ("gpt-6", .indigoCrane), ("gpt-5.1-codex", .indigoWolf), ("deepseek-reasoner", .fernOwl), ("grok-5-fast", .roseHare),
    ])
    func folds(_ id: String, _ animal: BrandMark) throws {
        #expect(look(wearing(.lanterns), id) == animal, "\(id)")
        let piece = try #require(look(wearing(.chess), id)?.chess?.piece)
        #expect(animal.lantern?.animal == LanternAnimal(piece) && animal.company == AvatarPack.lanterns.title)
        #expect(wearing(.lanterns).house(.claude).mark == .snowDragon)
    }

    @Test("the welcome's table has a row for the app's own cast and one for every pack, and one of them is worn")
    func table() {
        for worn in [nil] + AvatarPack.allCases.map(Optional.some) {
            var looks = MarkLooks()
            looks.pack = worn
            let table = WelcomeAvatars.reading(looks: looks) { $0?.pack == nil }
            #expect(table.options.map(\.pack) == [nil] + AvatarPack.allCases.map(Optional.some))
            #expect(table.options.filter(\.isChosen).map(\.pack) == [worn])
            #expect(table.options.filter(\.needsPro).allSatisfy { $0.pack != nil && $0.pack != worn && $0.spoken.contains(AvatarGate.requirement) })
            for option in table.options {
                #expect(option.stands.map(\.tier) == PowerTier.lit && Set(option.stands.map(\.avatar)).count == 5, "\(option.id)")
                #expect(option.stands.allSatisfy { $0.avatar.pack == option.pack } && !option.title.isEmpty && !option.line.isEmpty)
            }
        }
        let open = WelcomeAvatars.reading(looks: .automatic) { _ in true }
        #expect(open.options.allSatisfy { !$0.needsPro && $0.stands.allSatisfy { $0.share == 1 } })
        #expect(open.levels.map(\.tier) == PowerTier.lit && Set(open.levels.map(\.title)).count == 5 && open.levels.allSatisfy { !$0.title.isEmpty })
    }

    @Test("the CLI's short name for a model wears what the model does")
    func names() {
        let looks = wearing(.chess)
        for (id, name) in [("claude-opus-5-6", "opus"), ("claude-fable-5-2", "fable"), ("claude-haiku-5-5", "haiku[1m]")] {
            #expect(look(looks, id) == look(looks, name))
        }
        #expect(Set(AvatarPack.allCases.map(\.title)).count == AvatarPack.allCases.count)
    }

    @Test("what the person chose stays over the pack, a maker is its king, and a service, an agent and a stranger keep their own")
    func order() {
        var looks = wearing(.chess)
        #expect(looks.house(.claude).mark == .ivoryKing && looks.house(.openRouter).mark == .openRouter && looks.house(.openCode).mark == .openCode)
        #expect(look(looks, "zzyzx-local") == nil)
        #expect(looks.face(model: "claude-opus-5-6", providerID: nil, maker: .claude, agent: .claudeCode).hero == .ivoryQueen)
        #expect(looks.face(model: nil, providerID: nil, maker: nil, agent: .claudeCode).hero == .ivoryKing)
        #expect(looks.face(model: nil, providerID: nil, maker: nil, agent: .openCode).hero == nil)
        let mixed = AgentCrest(
            agent: .openCode, name: "opencode", maker: .deepSeek,
            dress: looks.face(model: "deepseek-v4", providerID: nil, maker: .deepSeek, agent: .openCode))
        #expect(mixed.hero == .jadeQueen && mixed.corner == .openCode)
        looks.set(MarkChoice(mark: .kimi), for: .house(.claude))
        looks.set(MarkChoice(mark: .goose), for: .model(id: "claude-opus-5-6", name: "Opus 5.6", maker: .claude))
        #expect(look(looks, "claude-opus-5-6") == .goose && look(looks, "claude-haiku-5-5") == .kimi && look(looks, "gpt-6") == .onyxQueen)
        #expect(MarkSubject.model(id: "claude-opus-5-6", name: "Opus 5.6", maker: .claude).automatic(in: looks) == .kimi)
        #expect(MarkSubject.house(.claude).automatic(in: looks) == .ivoryKing)
    }

    @Test("every maker plays for an army, and the four most played for one each")
    func armies() {
        #expect(Set([BrandMark.claude, .openAI, .gemini, .grok].map(ChessArmy.of)).count == 4)
        for maker in BrandMark.Cast.creatures.marks { #expect(AvatarPack.chess.avatar(maker: maker)?.chess?.piece == .king) }
        for maker in BrandMark.allCases {
            for other in BrandMark.allCases where maker.cast == .creatures && other.cast == .creatures && maker.isKin(of: other) {
                #expect(ChessArmy.of(maker) == ChessArmy.of(other), "\(maker) and \(other) are one house")
            }
        }
    }

    @Test("the pack is one choice of the ledger, is taken back like any other, and one from a later version is kept unread")
    func shared() throws {
        var ledger = MarkLookLedger()
        ledger.record(from: .automatic, to: wearing(.chess), now: Date(timeIntervalSince1970: 1))
        #expect(ledger.looks == wearing(.chess) && !ledger.looks.isAutomatic && ledger.choices.count == 1)
        let stored = try JSONDecoder().decode(MarkLooks.self, from: JSONEncoder().encode(wearing(.chess)))
        #expect(stored == wearing(.chess))
        ledger.record(from: wearing(.chess), to: .automatic, now: Date(timeIntervalSince1970: 2))
        #expect(ledger.looks == .automatic)
        var later = MarkLookLedger()
        later.choices["pack"] = .made("dinosaurs", over: nil, now: Date(timeIntervalSince1970: 3))
        #expect(later.looks.isAutomatic && later.choices["pack"]?.value == "dinosaurs")
        #expect(MarkLookWords.summary(wearing(.chess)) == AvatarPack.chess.title)
    }

    @Test("an avatar is given to a model and taken back from its own page")
    func wearers() throws {
        let models = [
            ModelInfo(id: "claude-opus-5-6", name: "Opus 5.6", providerID: "anthropic"),
            ModelInfo(id: "claude-haiku-5-5", name: "Haiku 5.5", providerID: "anthropic"),
            ModelInfo(id: "gpt-6", name: "GPT-6", providerID: "openai"),
        ]
        var looks = MarkLooks()
        let catalog = MarkCatalog(models: models, agents: [.claudeCode], looks: looks)
        let queen = AvatarWearers(.onyxQueen, catalog: catalog)
        let haiku = try #require(catalog.sections.flatMap(\.subjects).first { $0.title == "Haiku 5.5" })
        #expect(queen.sections(looks: looks) == catalog.sections && queen.standing(haiku, looks: looks) == .no)
        looks.set(MarkChoice(badge: .mark(.groq)), for: haiku)
        queen.toggle(haiku, in: &looks)
        #expect(queen.standing(haiku, looks: looks) == .chosen && haiku.look(in: looks) == MarkLook(.onyxQueen, badge: .groq))
        #expect(queen.sections(looks: looks).first?.subjects == [haiku])
        #expect(AvatarWearers.summary(of: .onyxQueen, in: catalog, looks: looks) == "Haiku 5.5")
        looks.pack = .chess
        let gpt = try #require(catalog.sections.flatMap(\.subjects).first { $0.title == "GPT-6" })
        #expect(queen.standing(gpt, looks: looks) == .follows)
        let all = queen.sections(looks: looks).flatMap(\.subjects)
        #expect(Set(all).count == all.count && all.count == catalog.sections.flatMap(\.subjects).count)
        queen.toggle(haiku, in: &looks)
        #expect(queen.standing(haiku, looks: looks) == .no && haiku.look(in: looks) == MarkLook(.ivoryPawn, badge: .groq))
        queen.toggle(gpt, in: &looks)
        looks.pack = nil
        #expect(queen.standing(gpt, looks: looks) == .chosen)
    }
}
