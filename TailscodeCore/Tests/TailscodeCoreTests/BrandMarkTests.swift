import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A company is recognised by its own mark, in its own colour")
struct BrandMarkTests {
    @Test("Every mark has an outline that stays inside its box and closes what it opens")
    func everyMarkIsDrawn() {
        for mark in BrandMark.allCases {
            let steps = mark.outline.steps
            guard case .move = steps.first else {
                Issue.record("\(mark) does not open with a move")
                continue
            }
            #expect(steps.count > 3, "\(mark)")
            #expect(steps.last == .close, "\(mark)")
            let reach = steps.flatMap { step -> [Double] in
                switch step {
                case .move(let x, let y), .line(let x, let y): return [x, y]
                case .curve(let x1, let y1, let x2, let y2, let x, let y): return [x1, y1, x2, y2, x, y]
                case .close: return []
                }
            }
            #expect(reach.allSatisfy { $0 > -3 && $0 < BrandOutline.box + 3 }, "\(mark)")
            let ends = steps.compactMap { step -> Double? in
                switch step {
                case .move(let x, _), .line(let x, _), .curve(_, _, _, _, let x, _): return x
                case .close: return nil
                }
            }
            #expect((ends.max() ?? 0) - (ends.min() ?? 0) > BrandOutline.box / 2, "\(mark)")
        }
        #expect(BrandMark.drawn.count == BrandMark.allCases.count)
    }

    @Test("An outline is read from the words the generator writes, and a damaged one draws short")
    func outlineIsRead() {
        let outline = BrandOutline(drawn: "M 1 2 L 3 4.5 C 1 1 2 2 3 3 Z")
        #expect(
            outline.steps == [
                .move(x: 1, y: 2), .line(x: 3, y: 4.5), .curve(x1: 1, y1: 1, x2: 2, y2: 2, x: 3, y: 3),
                .close,
            ])
        #expect(BrandOutline(drawn: "M 1 2 L 3 Q 9").steps == [.move(x: 1, y: 2)])
        #expect(BrandOutline(drawn: "").steps.isEmpty)
    }

    @Test("A model wears its maker's mark: the house, the maker a gateway files it under, its line")
    func makers() {
        #expect(BrandMark.maker(id: "deepseek/deepseek-v4-pro") == .deepSeek)
        #expect(BrandMark.maker(id: "openrouter/anthropic/claude-opus-5.5") == .claude)
        #expect(BrandMark.maker(id: "opus", providerID: "anthropic") == .claude)
        for word in ["Opus", "Sonnet", "Haiku", "Fable", "Opus 4.8"] {
            #expect(BrandMark.maker(id: word, name: word) == .claude, "\(word), as a sent message names it")
        }
        #expect(BrandMark.maker(id: "qwen-3-opus-distill") == .qwen, "a house's own name comes first")
        #expect(BrandMark.maker(id: "openrouter/openai/gpt-5.6-codex") == .openAI)
        #expect(BrandMark.maker(id: "openrouter/nvidia/nemotron-3-ultra-550b-a55b:free") == .nvidia)
        #expect(BrandMark.maker(id: "ollama-cloud/nemotron-3-ultra") == .nvidia)
        #expect(BrandMark.maker(id: "openrouter/~z-ai/glm-flash-latest") == .zai)
        #expect(BrandMark.maker(id: "openrouter/tencent/hy4") == .hunyuan)
        #expect(BrandMark.maker(id: "ollama-cloud/hy4", name: "hy4") == .hunyuan)
        #expect(BrandMark.maker(id: "openrouter/meta/muse-spark-1.2") == .meta)
        #expect(BrandMark.maker(id: "ollama-cloud/mimo-v2.6-flash") == .xiaomi)
        #expect(BrandMark.maker(id: "llama-swap/pennyroyal") == .qwen)
        #expect(BrandMark.maker(id: "pennyroyal", name: "Pennyroyal") == .qwen)
        #expect(BrandMark.maker(id: "openrouter/openrouter/auto") == .openRouter)
        #expect(BrandMark.maker(id: "ollama-cloud/inkling-2-small") == nil)
        #expect(BrandMark.maker(id: "openrouter/free") == nil)
    }

    @Test("A model as it was picked wears the maker of the row its server lists, never the agent's")
    func pickedModels() {
        let catalog = [
            ModelInfo(id: "optimus-prime", name: "Qwen 3.7 Max", providerID: "llama-swap"),
            ModelInfo(id: "gpt-6", name: "GPT-6", providerID: "hermes", agentName: "Hermes"),
        ]
        #expect(BrandMark.maker(of: ModelSelection(providerID: "llama-swap", modelID: "optimus-prime"), in: catalog) == .qwen)
        #expect(BrandMark.maker(of: ModelSelection(providerID: "hermes", modelID: "gpt-6"), in: catalog) == .openAI)
        #expect(BrandMark.maker(of: ModelSelection(providerID: "", modelID: "gpt-6"), in: catalog) == .openAI)
        #expect(BrandMark.maker(of: ModelSelection(providerID: "anthropic", modelID: "opus"), in: []) == .claude)
        #expect(BrandMark.maker(of: ModelSelection(providerID: "nobody", modelID: "ghost"), in: catalog) == nil)
    }

    @Test("A door wears the mark of the service or the agent behind it, and a heading its house's")
    func doorsAndHeadings() {
        #expect(BrandMark.door("opencode-go") == .openCode)
        #expect(BrandMark.door("opencode") == .openCode)
        #expect(BrandMark.door("omp") == .ohMyPi)
        #expect(BrandMark.door("xai-oauth") == .xAI)
        #expect(BrandMark.door("Ollama-Cloud") == .ollama)
        #expect(BrandMark.door("anthropic") == .anthropic)
        #expect(BrandMark.door("llama-swap") == nil)
        #expect(BrandMark.heading("deepseek") == .deepSeek)
        #expect(BrandMark.heading("claude") == .claude)
        #expect(BrandMark.heading("·agent·opencode·deepseek") == .deepSeek)
        #expect(BrandMark.heading("·agent·hermes") == .hermes)
        #expect(BrandMark.heading("·agent·opencode··other") == nil)
        #expect(BrandMark.heading("·yours") == nil)
        #expect(BrandMark.heading("·earlier") == nil)
    }

    @Test("A mark's colour is its house's hue, readable on the canvas, and one ink where the mark is")
    func colours() throws {
        for canvas in [("#0b0b0f", true), ("#ffffff", false)] {
            for mark in BrandMark.allCases {
                guard let hex = mark.hex(onCanvas: canvas.0, isDark: canvas.1) else { continue }
                let ratio = try #require(Contrast.ratio(hex, on: canvas.0), "\(mark)")
                #expect(ratio >= Contrast.readable - 0.05, "\(mark) \(hex) on \(canvas.0)")
            }
        }
        #expect(BrandMark.deepSeek.hex(onCanvas: "#0b0b0f", isDark: true)
            == ModelTint.hex(.deepseek, onCanvas: "#0b0b0f", isDark: true))
        #expect(BrandMark.ollama.hex(onCanvas: "#0b0b0f", isDark: true) == nil)
        #expect(BrandMark.openCode.hex(onCanvas: "#ffffff", isDark: false) == nil)
        #expect(BrandMark.openRouter.hex(onCanvas: "#ffffff", isDark: false) != nil)
    }

    @Test("Every character stands clear of the fire of every level, in every theme and every style")
    func characterIsSeenInItsFire() throws {
        let palettes = AppTheme.all.flatMap { [$0.dark.corrected(), $0.light.corrected()] }
        var grounds = palettes.map { (canvas: $0.canvas, isDark: $0.isDark, ink: $0.faceInk) }
        grounds += [("#000000", true, "#ffffff"), ("#1c1c1e", true, "#ffffff"), ("#ffffff", false, "#000000")]
        for style in PowerStyle.all {
            for tier in PowerTier.lit {
                for (canvas, isDark, plain) in grounds {
                    let fire = try Self.fire(tier, of: style, on: canvas, isDark: isDark)
                    for mark in BrandMark.allCases {
                        let ink = mark.hex(onCanvas: canvas, isDark: isDark) ?? plain
                        let apart = try #require(Contrast.distance(ink, fire))
                        #expect(apart >= 0.13, "\(mark) \(ink) in \(style.name) \(tier), \(fire), on \(canvas): \(apart)")
                    }
                }
            }
        }
    }

    /// The colour right behind a character hard at work at `tier`: its aura's glow and every layer
    /// of its flames, laid on the canvas in the order a client paints them.
    private static func fire(_ tier: PowerTier, of style: PowerStyle, on canvas: String, isDark: Bool) throws -> String {
        var motion = FaceMotion(seed: "fire", power: Power(PowerSetting(style: style.id)))
        let crest = AgentCrest(agent: nil, name: "", maker: .claude, tier: tier)
        let aura = motion.frame(at: 0, pose: .working, crest: crest, dark: isDark).aura
        var ground = try #require(Contrast.channels(canvas))
        func lay(_ color: FaceRGB, _ alpha: Double) {
            ground.red += (color.red - ground.red) * alpha
            ground.green += (color.green - ground.green) * alpha
            ground.blue += (color.blue - ground.blue) * alpha
        }
        for glow in aura.glows { lay(glow.color, glow.alpha * 0.4) }
        let flames = aura.behind.filter { $0.line == 0 }
        try #require(flames.count >= 3)
        for flame in flames.prefix(3) { lay(flame.color, flame.alpha) }
        return Contrast.hex(red: ground.red, green: ground.green, blue: ground.blue)
    }
}
