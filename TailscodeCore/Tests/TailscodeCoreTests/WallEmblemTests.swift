import Foundation
import Testing

@testable import TailscodeCore

private func emblem(_ model: String, _ effort: String? = nil, providerID: String? = nil) -> WallEmblem? {
    WallEmblem(chip: ModelBadge.chip(model: model, effort: effort, providerID: providerID, catalog: []))
}

@Suite struct WallEmblemTests {
    @Test func aMakerIsToldByItsOwnMark() {
        #expect(emblem("claude-fable-5")?.mark == .claude)
        #expect(emblem("claude-haiku-5")?.mark == .claude)
        #expect(emblem("gpt-5.1-codex")?.mark == .openAI)
        #expect(emblem("gemini-3-pro")?.mark == .gemini)
        #expect(emblem("grok-4-fast")?.mark == .grok)
        #expect(emblem("llama-4-70b")?.mark == .meta)
        #expect(emblem("mistral-large")?.mark == .mistral)
        #expect(emblem("deepseek-reasoner")?.mark == .deepSeek)
        #expect(emblem("qwen3-coder:30b")?.mark == .qwen)
        #expect(emblem("kimi-k2")?.mark == .kimi)
        #expect(emblem("hunyuan-turbo")?.mark == .hunyuan)
        #expect(emblem("zorblax-7")?.mark == nil)
    }

    @Test func aTileWithNoModelWearsNothing() {
        #expect(WallEmblem(chip: nil) == nil)
    }

    @Test func aModelRanksAmongItsMakers() {
        #expect(emblem("claude-haiku-5")?.rank == 0)
        #expect(emblem("claude-sonnet-5")?.rank == 1)
        #expect(emblem("claude-opus-5")?.rank == 2)
        #expect(emblem("claude-fable-5")?.rank == 3)
        #expect(emblem("gpt-5.1-codex-mini")?.rank == 0)
        #expect(emblem("gpt-5.1-codex")?.rank == 2)
        #expect(emblem("gemini-3-flash")?.rank == 0)
        #expect(emblem("qwen3:8b")?.rank == 0)
        #expect(emblem("qwen3-coder:30b")?.rank == 1)
        #expect(emblem("gpt-oss:120b")?.rank == 2)
        #expect(emblem("grok-4")?.rank == 1)
    }

    @Test func theEffortLightsItsPips() {
        #expect(emblem("claude-opus-5", "low")?.litPips == 1)
        #expect(emblem("claude-opus-5", "medium")?.litPips == 2)
        #expect(emblem("claude-opus-5", "max")?.litPips == 5)
        #expect(emblem("claude-opus-5", "none")?.litPips == 0)
        #expect(emblem("claude-opus-5", Ultracode.effortLevel)?.litPips == 5)
        #expect(emblem("claude-opus-5", Ultracode.effortLevel)?.power == true)
        #expect(emblem("claude-opus-5")?.litPips == nil)
        #expect(emblem("claude-opus-5", "auto")?.litPips == nil)
    }

    @Test func whatIsWornIsReadOncePerModelAndNeverMixedUp() {
        let chips = AgentDemo.wallScenes(now: Date(timeIntervalSince1970: 1_800_000_000)).flatMap(\.wall.tiles)
            .compactMap(\.chip)
        #expect(!chips.isEmpty)
        for chip in chips + chips { #expect(WallEmblem.worn(for: chip) == WallEmblem(chip: chip)) }
        for model in (0..<200).map({ "model-\($0)" }) {
            let chip = ModelBadge.chip(model: model, effort: "high", providerID: nil, catalog: [])
            #expect(WallEmblem.worn(for: chip) == WallEmblem(chip: chip))
        }
        #expect(WallEmblem.worn(for: nil) == nil)
        #expect(WallEmblem.worn(for: ModelChip(name: "", family: nil, effort: nil)) == nil)
    }
}
