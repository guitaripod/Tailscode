import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("How full the context window is")
struct ContextWindowTests {
    private static func user(_ id: String, _ text: String) -> ChatMessage {
        ChatMessage(
            id: id, role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text(text))], createdAt: Date())
    }

    private static func assistant(
        _ id: String, model: String? = "claude-opus-4-8-20260101", text: String = "ok",
        usage: MessageUsage? = nil, context: MessageUsage? = nil, provider: String? = nil
    ) -> ChatMessage {
        ChatMessage(
            id: id, role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text(text))], createdAt: Date(),
            providerID: provider, modelID: model, usage: usage, context: context)
    }

    private static func seam(_ id: String, after: Int?, summary: String = "") -> ChatMessage {
        ChatMessage(
            id: id, role: .system, agentType: .claudeCode,
            parts: [
                MessagePart(
                    id: "c",
                    kind: .compaction(Compaction(tokensBefore: 180_000, tokensAfter: after, summary: summary)))
            ], createdAt: Date())
    }

    @Test("The fill is the last request's footprint, never the turn's bill")
    func footprintNotBill() {
        let bill = MessageUsage(input: 400, output: 3000, cacheRead: 900_000, cacheWrite: 5_000)
        let footprint = MessageUsage(input: 20, output: 700, cacheRead: 140_000, cacheWrite: 0)
        let fill = ContextFill.read(messages: [
            Self.user("u1", "go"), Self.assistant("a1", usage: bill, context: footprint),
        ])
        #expect(fill?.used == 140_720)
        #expect(fill?.basis == .reported)
        #expect(fill?.window == 200_000)
        #expect(fill?.percent == 70)
        #expect(fill?.tone == .attention)
        #expect(fill?.badge == "70% · 140.7k")
    }

    @Test("A transcript nobody measured is estimated and says so")
    func estimatedWhenUnreported() {
        let fill = ContextFill.read(messages: [
            Self.user("u1", String(repeating: "word ", count: 800)),
            Self.assistant("a1", text: String(repeating: "word ", count: 800)),
        ])
        #expect(fill?.basis == .estimated)
        #expect(fill?.isEstimate == true)
        #expect(fill?.badge.hasPrefix("1% · ~") == true)
    }

    @Test("A compaction resets the count to what survived it")
    func compactionResets() {
        let fill = ContextFill.read(messages: [
            Self.user("u1", "go"),
            Self.assistant("a1", context: MessageUsage(input: 10, output: 10, cacheRead: 190_000)),
            Self.seam("s1", after: 24_000),
            Self.user("u2", "carry on"),
        ])
        #expect(fill?.used == 24_000)
        #expect(fill?.basis == .compacted)
        #expect(fill?.tone == .quiet)
    }

    @Test("An answer after the seam is the fill again")
    func answerAfterSeamWins() {
        let fill = ContextFill.read(messages: [
            Self.seam("s1", after: 24_000),
            Self.user("u2", "carry on"),
            Self.assistant("a2", context: MessageUsage(input: 100, output: 900, cacheRead: 30_000)),
        ])
        #expect(fill?.used == 31_000)
        #expect(fill?.basis == .reported)
    }

    @Test("The catalog's limit outranks the name, and an alias matches a dated id")
    func catalogOutranksName() {
        let catalog = [
            ModelInfo(id: "opus", name: "Opus", providerID: "anthropic", contextWindow: 1_000_000),
            ModelInfo(id: "qwen3-coder:30b", name: "Qwen", providerID: "ollama", contextWindow: 65_536),
        ]
        #expect(ContextWindow.resolve(model: "claude-opus-4-8-20260101", catalog: catalog, observed: 10) == 1_000_000)
        #expect(ContextWindow.resolve(model: "qwen3-coder:30b", catalog: catalog, observed: 10) == 65_536)
        #expect(ContextWindow.resolve(model: "claude-sonnet-5", catalog: catalog, observed: 10) == 200_000)
    }

    @Test("One id at two providers is measured against the provider that runs it")
    func providerChoosesTheWindow() {
        let catalog = [
            ModelInfo(id: "glm-5.3", name: "GLM", providerID: "opencode-go", contextWindow: 200_000),
            ModelInfo(id: "glm-5.3", name: "GLM", providerID: "llama-server", contextWindow: 131_072),
        ]
        #expect(
            ContextWindow.resolve(
                model: "glm-5.3", providerID: "opencode-go", catalog: catalog, observed: 10)
                == 200_000)
        #expect(
            ContextWindow.resolve(
                model: "glm-5.3", providerID: "llama-server", catalog: catalog, observed: 10)
                == 131_072)
        #expect(ContextWindow.resolve(model: "glm-5.3", catalog: catalog, observed: 10) == 131_072)
    }

    @Test("A provider path or a server tag still finds the model it names")
    func prefixedAndTaggedIds() {
        let catalog = [
            ModelInfo(
                id: "deepseek-v4.1-flash", name: "DeepSeek", providerID: "opencode-go",
                contextWindow: 1_000_000)
        ]
        #expect(
            ContextWindow.resolve(
                model: "deepseek-ai/deepseek-v4.1-flash", catalog: catalog, observed: 10)
                == 1_000_000)
        #expect(
            ContextWindow.resolve(
                model: "deepseek-v4.1-flash:1017", catalog: catalog, observed: 10) == 1_000_000)
        #expect(
            ContextWindow.resolve(
                model: "deepseek-v4.1-flash-free", catalog: catalog, observed: 10) == 200_000)
    }

    @Test("Without a catalog, a model's generation decides its window")
    func nameTableSpeaksTheGeneration() {
        #expect(
            ContextWindow.resolve(model: "deepseek-v4.1-flash", catalog: [], observed: 119_000)
                == 1_000_000)
        #expect(
            ContextWindow.resolve(model: "deepseek-v4.1-flash-free", catalog: [], observed: 119_000)
                == 200_000)
        #expect(
            ContextWindow.resolve(model: "deepseek-v3.2", catalog: [], observed: 119_000) == 128_000)
    }

    @Test("A door is the server's name, never the model's")
    func doorsDoNotLeakIntoTheNameTable() {
        #expect(
            ContextWindow.resolve(
                model: "llama-swap/optimus-crime", catalog: [], observed: 10) == 524_288)
        #expect(
            ContextWindow.resolve(
                model: "llama-swap/groot-19b-a3b-nvfp4", catalog: [], observed: 10) == nil)
        #expect(
            ContextWindow.resolve(
                model: "llama-swap/llama-3.1-70b", catalog: [], observed: 10) == 131_072)
    }

    @Test("A door written as a pair does not answer for the model either")
    func pairedDoorsDoNotLeakIntoTheNameTable() {
        #expect(ContextWindow.known(#"["llama-swap","groot-19b"]"#) == nil)
        #expect(ContextWindow.known(#"["llama-swap","optimus-crime"]"#) == 524_288)
    }

    @Test("One model behind two doors of an agent holds what the picked door states")
    func thePickedDoorAnswers() {
        let catalog = [
            ModelInfo(
                id: "ollama-cloud/minimax-m3", name: "M3", providerID: "omp", contextWindow: 512_000),
            ModelInfo(
                id: "opencode-go/minimax-m3", name: "M3", providerID: "omp", contextWindow: 1_000_000),
        ]
        for (door, window) in [("ollama-cloud", 512_000), ("opencode-go", 1_000_000)] {
            #expect(
                ContextWindow.resolve(
                    model: "\(door)/minimax-m3", providerID: "omp", catalog: catalog, observed: 10)
                    == window)
            #expect(
                CarryPlan.window(
                    of: ModelSelection(providerID: "omp", modelID: "\(door)/minimax-m3"), in: catalog)
                    == window)
        }
        #expect(
            ContextWindow.resolve(
                model: "minimax-m3", providerID: "omp", catalog: catalog, observed: 10) == 512_000)
    }

    @Test("A catalog limit the fill runs past is a full window, not an unknown one")
    func catalogWindowIsAuthoritative() {
        let catalog = [ModelInfo(id: "tiny", name: "Tiny", providerID: "server", contextWindow: 64_000)]
        #expect(ContextWindow.resolve(model: "tiny", catalog: catalog, observed: 90_000) == 64_000)
        let fill = ContextFill.read(
            messages: [
                Self.assistant(
                    "a1", model: "tiny", context: MessageUsage(input: 60_000, output: 30_000))
            ], catalog: catalog)
        #expect(fill?.window == 64_000)
        #expect(fill?.percent == 100)
        #expect(fill?.tone == .danger)
    }

    @Test("The transcript's own provider picks the window the message was written in")
    func messageProviderChoosesTheWindow() {
        let catalog = [
            ModelInfo(id: "glm-5.3", name: "GLM", providerID: "opencode-go", contextWindow: 200_000),
            ModelInfo(id: "glm-5.3", name: "GLM", providerID: "ollama-cloud", contextWindow: 131_072),
        ]
        let fill = ContextFill.read(
            messages: [
                Self.assistant(
                    "a1", model: "glm-5.3", context: MessageUsage(input: 10_000, output: 100),
                    provider: "opencode-go")
            ], catalog: catalog)
        #expect(fill?.window == 200_000)
        #expect(fill?.providerID == "opencode-go")
    }

    @Test("A name nobody knows has no share, only a count")
    func unknownModelHasNoShare() {
        let fill = ContextFill.read(
            messages: [
                Self.user("u1", "go"),
                Self.assistant("a1", model: "mystery-7b", context: MessageUsage(input: 5_000, output: 500)),
            ])
        #expect(fill?.window == nil)
        #expect(fill?.percent == nil)
        #expect(fill?.badge == "5.5k")
        #expect(fill?.tone == .quiet)
        #expect(fill?.summary.contains("not reported") == true)
    }

    @Test("A fill past Claude's matched window is the million-token window")
    func stretchesToTheMillion() {
        let fill = ContextFill.read(messages: [
            Self.assistant("a1", model: "claude-opus-4-8", context: MessageUsage(input: 1000, cacheRead: 450_000)),
        ])
        #expect(fill?.window == 1_000_000)
        #expect(fill?.percent == 45)
    }

    @Test("A local model on the person's own machine reads the same way")
    func localModel() {
        let fill = ContextFill.read(
            messages: [
                Self.assistant("a1", model: "qwen3:30b", context: MessageUsage(input: 40_000, output: 2_000)),
            ], catalog: [ModelInfo(id: "qwen3:30b", name: "Qwen", providerID: "ollama", contextWindow: 262_144)])
        #expect(fill?.window == 262_144)
        #expect(fill?.percent == 16)
        #expect(fill?.slices.map(\.id) == ["input", "output"])
    }

    @Test("Slices are shares of the window and the words carry the tone")
    func slicesAndWords() {
        let fill = ContextFill(
            used: 170_000, window: 200_000, model: "claude-fable-5", basis: .reported,
            tiers: MessageUsage(input: 4_000, output: 6_000, cacheRead: 160_000))
        #expect(fill.tone == .danger)
        #expect(fill.advice != nil)
        #expect(fill.slices.first?.id == "cacheRead")
        #expect(abs((fill.slices.first?.share ?? 0) - 0.8) < 0.001)
        #expect(fill.headline == "170.0k of 200.0k")
        #expect(fill.summary.contains("85%"))
        #expect(fill.facts.map(\.label) == ["in use", "window", "free", "model"])
    }

    @Test("Switching models re-reads the share against the next model's window")
    func rewindowFollowsTheChosenModel() {
        let fill = ContextFill.read(messages: [
            Self.assistant("a1", model: "claude-opus-4-8", context: MessageUsage(input: 1000, cacheRead: 149_000)),
        ])!
        #expect(fill.percent == 75)
        let million = fill.rewindowed(model: "opus[1m]", catalog: [])
        #expect(million.window == 1_000_000)
        #expect(million.percent == 15)
        #expect(million.used == fill.used)
        #expect(million.slices.map(\.tokens) == fill.slices.map(\.tokens))
        #expect(million.model == "opus[1m]")
        let local = fill.rewindowed(
            model: "qwen38-nvfp4",
            catalog: [ModelInfo(id: "qwen38-nvfp4", name: "Qwen", providerID: "llama-server", contextWindow: 262_144)])
        #expect(local.window == 262_144)
        #expect(fill.rewindowed(model: nil, catalog: []) == fill)
        #expect(fill.rewindowed(model: "claude-opus-4-8", catalog: []) == fill)
    }

    @Test("The band segment wears the fill and opens it")
    func bandSegment() {
        let fill = ContextFill(used: 20_000, window: 200_000, model: "claude-haiku-4-5", basis: .reported)
        var state = ConversationState()
        state.connection = .live
        let facts = StatusFacts.from(state: state, agents: [], usage: nil, attachments: 0, context: fill)
        let segment = facts.segments.first { $0.id == "context" }
        #expect(segment?.text == "10% · 20.0k")
        #expect(segment?.css == "seg-dim")
        #expect(segment?.action == .range)
        #expect(abs((segment?.meter ?? 0) - 0.1) < 0.001)
    }
    @Test("A slice smaller than the rounding reads under one percent, not zero")
    func aSmallSliceSaysUnderOnePercent() {
        #expect(StatusFacts.share(518.0 / 1_000_000) == "<1%")
        #expect(StatusFacts.share(0) == "0%")
        #expect(StatusFacts.share(0.186187) == "19%")
        #expect(StatusFacts.share(0.995) == "100%")
    }

}

