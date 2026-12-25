import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct MarkLooksTests {
    private func model(_ looks: MarkLooks, _ id: String, name: String? = nil, via provider: String? = nil) -> MarkLook? {
        looks.model(
            id: id, name: name, providerID: provider, maker: BrandMark.maker(id: id, name: name, providerID: provider))
    }

    private func subject(_ id: String, _ name: String) -> MarkSubject {
        .model(id: id, name: name, maker: BrandMark.maker(id: id, name: name))
    }

    @Test func nothingChosenChangesNothing() {
        let looks = MarkLooks.automatic
        for mark in BrandMark.allCases { #expect(looks.house(mark) == MarkLook(mark)) }
        #expect(model(looks, "openrouter/deepseek/deepseek-v4", via: "openrouter") == MarkLook(.deepSeek))
        #expect(looks.face(model: "gpt-5.2", providerID: nil, maker: .openAI, agent: .openCode) == .automatic)
    }

    @Test func theMostExactChoiceWinsForEachHalf() {
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .goose, badge: .mark(.fireworks)), for: .house(.deepSeek))
        #expect(model(looks, "deepseek-v4") == MarkLook(.goose, badge: .fireworks))
        looks.set(MarkChoice(mark: .kiro), for: subject("deepseek-v4", "DeepSeek V4"))
        #expect(model(looks, "deepseek-v4") == MarkLook(.kiro, badge: .fireworks))
        #expect(model(looks, "openrouter/deepseek/DeepSeek-V4", via: "openrouter")?.mark == .kiro)
        #expect(model(looks, "deepseek-r2") == MarkLook(.goose, badge: .fireworks))
        looks.set(MarkChoice(badge: .none), for: subject("deepseek-v4", "DeepSeek V4"))
        #expect(model(looks, "deepseek-v4") == MarkLook(.goose))
        #expect(model(looks, "DeepSeek V4")?.badge == nil)
    }

    @Test func anAliasDressesEveryVersionItStandsForAndAVersionOnlyItself() {
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .hermes, badge: .mark(.byteDance)), for: subject("opus", "Opus"))
        let wizard = MarkLook(.hermes, badge: .byteDance)
        for id in ["opus", "Opus", "opus[1m]", "claude-opus-5-6", "claude-opus-5-6[1m]", "anthropic/claude-opus-4-8", "claude-opus-5-6-20261001"] {
            #expect(model(looks, id) == wizard, "\(id)")
        }
        #expect(model(looks, "claude-sonnet-5-6") == MarkLook(.claude) && model(looks, "qwen3-opus-distill")?.mark == .qwen)
        looks.set(MarkChoice(mark: .kiro), for: subject("claude-opus-5-2", "Opus 5.2"))
        for id in ["claude-opus-5-2", "claude-opus-5-2[1m]", "claude-opus-5-2-20260901"] { #expect(model(looks, id)?.mark == .kiro, "\(id)") }
        #expect(model(looks, "claude-opus-5-6") == wizard && model(looks, "opus") == wizard)
        var one = MarkLooks()
        one.set(MarkChoice(mark: .kiro), for: subject("claude-opus-5-2", "Opus 5.2"))
        one.set(MarkChoice(mark: .goose), for: subject("opus[1m]", "Opus 1M"))
        #expect(model(one, "opus")?.mark == .claude && model(one, "claude-opus-5-6")?.mark == .claude)
        #expect(model(one, "opus[1m]")?.mark == .goose && model(one, "claude-opus-5-2")?.mark == .kiro)
        var local = MarkLooks()
        local.set(MarkChoice(mark: .ollama), for: subject("Qwen3-Next-80B-GGUF", "Qwen3 Next"))
        #expect(model(local, "ollama/qwen3-next-80b:latest")?.mark == .ollama && model(local, "qwen3-next-30b")?.mark == .qwen)
    }

    @Test func anAgentWhoseModelNobodyKnowsWearsItsHousesIcon() throws {
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .hermes, badge: .mark(.byteDance)), for: .house(.claude))
        looks.set(MarkChoice(mark: .goose), for: .house(.openAI))
        looks.set(MarkChoice(mark: .kiro), for: .house(.gemini))
        func hero(_ agent: BrandMark, _ maker: BrandMark? = nil) -> BrandMark? {
            looks.face(model: nil, providerID: nil, maker: maker, agent: agent).hero
        }
        #expect(looks.face(model: nil, providerID: nil, maker: nil, agent: .claudeCode) == MarkDress(hero: .hermes, corner: .mark(.byteDance)))
        #expect(looks.face(model: "default", providerID: nil, maker: nil, agent: .claudeCode).hero == .hermes)
        #expect(hero(.codex) == .goose && hero(.antigravity) == .kiro && hero(.gemini) == .kiro)
        #expect(hero(.openCode) == nil && hero(.ohMyPi) == nil && hero(.claudeCode, .deepSeek) == nil)
        looks.set(MarkChoice(mark: .together), for: .house(.claudeCode))
        #expect(looks.face(model: nil, providerID: nil, maker: nil, agent: .claudeCode) == MarkDress(hero: .together, corner: .mark(.byteDance)))
        #expect(hero(.claudeCode, .claude) == .hermes)
    }

    @Test func aNameAloneWearsWhatItsFaceDoes() {
        let chip = ModelChip(name: "Hermes · Bolt", family: nil, effort: nil)
        let opus = ModelChip(name: "Opus", family: .opus, effort: nil)
        let dress = MarkDress(hero: .kiro, corner: .mark(.groq))
        #expect(AgentCrest(agent: .hermes, name: "Hermes", maker: .qwen, dress: dress).look(of: chip) == MarkLook(.kiro, badge: .groq))
        #expect(AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude).look(of: opus) == MarkLook(.claude))
        #expect(AgentCrest(agent: .openCode, name: "opencode", maker: .deepSeek).look(of: ModelChip(name: "Whale", family: nil, effort: nil)) == MarkLook(.deepSeek))
    }

    @Test func aModelNobodyKnowsCanBeGivenAnIcon() {
        var looks = MarkLooks()
        #expect(model(looks, "zzyzx-local") == nil)
        looks.set(MarkChoice(badge: .mark(.nebius)), for: subject("zzyzx-local", "Zzyzx"))
        #expect(model(looks, "zzyzx-local") == nil)
        looks.set(MarkChoice(mark: .novita, badge: .mark(.nebius)), for: subject("zzyzx-local", "Zzyzx"))
        #expect(model(looks, "zzyzx-local") == MarkLook(.novita, badge: .nebius))
        #expect(model(looks, "Zzyzx") == MarkLook(.novita, badge: .nebius))
    }

    @Test func theCornerShowsWhatItIsAskedTo() {
        var looks = MarkLooks()
        looks.corner = .service
        #expect(model(looks, "openrouter/deepseek/deepseek-v4", via: "openrouter")?.badge == .openRouter)
        #expect(model(looks, "deepseek-v4", via: "deepseek")?.badge == nil)
        looks.set(MarkChoice(mark: .vercel), for: .house(.openRouter))
        #expect(model(looks, "openrouter/deepseek/deepseek-v4", via: "openrouter")?.badge == .vercel)
        #expect(
            looks.face(model: "deepseek-v4", providerID: "openrouter", maker: .deepSeek, agent: .openCode).corner
                == .mark(.vercel))
        looks.corner = .nothing
        #expect(looks.face(model: "deepseek-v4", providerID: nil, maker: .deepSeek, agent: .openCode).corner == .none)
    }

    @Test func aFaceWearsTheChoiceAndStaysWhoItIs() {
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .together, badge: .mark(.groq)), for: subject("claude-opus-5-2", "Opus 5.2"))
        let dress = looks.face(model: "claude-opus-5-2", providerID: nil, maker: .claude, agent: .claudeCode)
        let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude, dress: dress)
        #expect(crest.hero == .together && crest.corner == .groq)
        #expect(crest.spoken == "Claude Code")
        #expect(crest != AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude))
        var agents = MarkLooks()
        agents.set(MarkChoice(mark: .hermes), for: .house(.openCode))
        #expect(agents.face(model: "gpt-5.2", providerID: nil, maker: .openAI, agent: .openCode).corner == .mark(.hermes))
        #expect(agents.face(model: nil, providerID: nil, maker: nil, agent: .openCode).hero == .hermes)
        #expect(agents.face(model: "gpt-5.2", providerID: nil, maker: .openAI, agent: .codex) == .automatic)
    }

    @Test func theColosseumWearsWhatWasChosen() throws {
        let dress = MarkDress(hero: .hermes, corner: .mark(.byteDance))
        let crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude, tier: .two, dress: dress)
        for tier in PowerTier.allCases {
            #expect(crest.wearing(tier).hero == .hermes && crest.wearing(tier).corner == .byteDance)
        }
        #expect(crest.bareheaded.hero == .hermes && crest.bareheaded.corner == nil)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var tile = try #require(AgentDemo.colosseumWall(now: now, beat: 0, agents: 1).tiles.first)
        tile.crest = AgentCrest(agent: .claudeCode, name: "Claude Code", maker: .claude, tier: .two)
        let palette = WallPalette(palette: AppTheme.farReach.dark)
        let own = ColosseumGuise(tile, palette: palette)
        tile.crest = crest
        let guise = ColosseumGuise(tile, palette: palette)
        #expect(guise.mark == .hermes && own.mark == .claude)
        #expect(guise.hue == own.hue)
        var motion = FaceMotion(seed: "a", bare: true)
        let frame = motion.frame(at: 0, pose: .working, crest: guise.crest?.wearing(.rest), dark: true)
        #expect(!frame.corner.isEmpty)
        var inks = ColosseumOutliner.Inks(crest: guise.crest, palette: AppTheme.farReach.dark)
        var with = ColosseumOutliner(), without = ColosseumOutliner(), alone = frame, casting = ColosseumCasting()
        let nobody = ColosseumCast()
        alone.corner = []
        with.face(frame, in: (0, 0, 200), inks: &inks, casting: &casting, from: nobody)
        without.face(alone, in: (0, 0, 200), inks: &inks, casting: &casting, from: nobody)
        #expect(casting.isEmpty)
        #expect(with.fills.count > without.fills.count)
        #expect(with.points.allSatisfy { (0...200).contains($0.x) && (0...200).contains($0.y) })
    }

    @Test func choicesAreKeptAndUnknownOnesArePassedOver() throws {
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .kimi, badge: .none), for: .house(.openAI))
        looks.set(MarkChoice(badge: .mark(.ling)), for: subject("gpt-5.2", "GPT-5.2"))
        looks.corner = .service
        let data = try JSONEncoder().encode(looks)
        #expect(try JSONDecoder().decode(MarkLooks.self, from: data) == looks)
        let odd = #"{"houses":{"nobody":{"mark":"kimi"},"kimi":{"mark":"unicorn"},"grok":{"mark":"kimi","badge":"unicorn"}},"corner":"moon","models":7}"#
        let read = try JSONDecoder().decode(MarkLooks.self, from: Data(odd.utf8))
        #expect(read.houses == [.grok: MarkChoice(mark: .kimi)] && read.corner == .agent && read.models.isEmpty)
        looks.set(MarkChoice(), for: .house(.openAI))
        looks.set(MarkChoice(), for: subject("gpt-5.2", "GPT-5.2"))
        looks.corner = .agent
        #expect(looks.isAutomatic)
    }

    @Test func everyCharacterHasAnOwnNameAndAShelf() {
        let names = BrandMark.allCases.map(\.character)
        #expect(Set(names).count == BrandMark.allCases.count)
        #expect(BrandMark.Cast.allCases.flatMap(\.marks).count == BrandMark.allCases.count)
        #expect(BrandMark.Cast.workers.marks.count == 10 && BrandMark.Cast.places.marks.count == 15)
        #expect(MarkSlot.shelves("moth").flatMap(\.marks) == [.claude])
        #expect(MarkSlot.shelves("nothing at all").isEmpty)
    }

    @Test func thePageListsWhatIsOnOfferAndWhatWasDressed() {
        let models = [
            ModelInfo(id: "openrouter/deepseek/deepseek-v4", name: "DeepSeek V4", providerID: "openrouter"),
            ModelInfo(id: "claude-opus-5-2", name: "Opus 5.2", providerID: "anthropic"),
            ModelInfo(id: "zzyzx-local", name: "Zzyzx", providerID: "local"),
        ]
        var looks = MarkLooks()
        looks.set(MarkChoice(mark: .kimi), for: .house(.groq))
        looks.set(MarkChoice(mark: .kimi), for: subject("gone-model", "Gone"))
        let catalog = MarkCatalog(models: models, agents: [.claudeCode], looks: looks)
        func titles(_ id: String) -> [String] { catalog.sections.first { $0.id == id }?.subjects.map(\.title) ?? [] }
        #expect(titles("makers") == ["Claude", "DeepSeek"])
        #expect(titles("services").contains("Groq") && titles("services").contains("OpenRouter"))
        #expect(titles("agents") == ["Claude Code"])
        #expect(Set(titles("models:")) == ["Zzyzx", "Gone"])
        #expect(catalog.matching("opus", looks: looks).flatMap(\.subjects).map(\.title) == ["Opus 5.2"])
        #expect(catalog.matching("frog", looks: looks).flatMap(\.subjects).count == 2)
    }

    @Test func aFilmstripBuildsWhatIsNearAndFindsItsPlace() {
        #expect(ViewerFilmstrip.window(count: 300, index: 150, reach: 10) == 140..<161)
        #expect(ViewerFilmstrip.window(count: 5, index: 9, reach: 10) == 0..<5)
        #expect(ViewerFilmstrip.window(count: 0, index: 0).isEmpty)
        #expect(ViewerFilmstrip.neighbours(count: 5, index: 0) == [1, 2])
        #expect(ViewerFilmstrip.neighbours(count: 5, index: 3) == [4, 2, 1])
        #expect(ViewerFilmstrip.neighbours(count: 1, index: 0).isEmpty)
        #expect(ViewerFilmstrip.offset(of: 3, in: 0..<9, chosen: 1) == 3 * 48 + 16)
        #expect(ViewerFilmstrip.width(of: 0..<3) == 3 * 48 - 4 + 16)
    }
}
