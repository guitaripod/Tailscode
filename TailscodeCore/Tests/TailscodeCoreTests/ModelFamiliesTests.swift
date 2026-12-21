import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A codenamed model wears its maker's face", .serialized)
struct ModelFamiliesTests {
    private let catalog = [
        ModelInfo(
            id: "llama-swap/optimus-crime", name: "Optimus Crime", providerID: "omp",
            agentName: "Oh My Pi", family: "Qwen4-35B-A3B-Optimus-Crime"),
        ModelInfo(
            id: "llama-swap/bolt", name: "Bolt", providerID: "omp", agentName: "Oh My Pi",
            family: "NVIDIA-Nemotron-3.5-Bolt-74B-A9B-24GB"),
        ModelInfo(
            id: "llama-swap/phi-killer", name: "Phi Killer", providerID: "omp", agentName: "Oh My Pi",
            family: "Gemma-5-12B"),
        ModelInfo(id: "llama-swap/groot", name: "Groot", providerID: "omp", agentName: "Oh My Pi"),
    ]

    @Test("A family the server named places a codename by its id, however the chat files it")
    func familyByID() {
        ModelFamilies.forgetAllForTesting()
        defer { ModelFamilies.forgetAllForTesting() }
        #expect(BrandMark.maker(id: "llama-swap/optimus-crime") == nil)
        ModelFamilies.note(catalog)
        #expect(BrandMark.maker(id: "llama-swap/optimus-crime") == .qwen)
        #expect(BrandMark.maker(id: "optimus-crime", providerID: "llama-swap") == .qwen)
        #expect(BrandMark.maker(id: "custom:optimus-crime") == .qwen)
        #expect(BrandMark.maker(id: "llama-swap/bolt", name: "Bolt") == .nvidia)
        #expect(BrandMark.maker(id: "llama-swap/phi-killer", name: "Phi Killer") == .gemma)
        #expect(BrandMark.maker(id: "llama-swap/groot", name: "Groot") == nil)
    }

    @Test("An omp chat on Optimus Crime is Qwen's character with Pi in the corner")
    func crest() {
        ModelFamilies.forgetAllForTesting()
        defer { ModelFamilies.forgetAllForTesting() }
        ModelFamilies.note(catalog)
        let crest = AgentCrest(
            agent: .ohMyPi, name: "Oh My Pi",
            maker: BrandMark.maker(id: "llama-swap/optimus-crime", providerID: "omp"))
        #expect(crest.hero == .qwen)
        #expect(crest.corner == .ohMyPi)
    }

    @Test("What was learned outlives the process that learned it")
    func persisted() {
        ModelFamilies.forgetAllForTesting()
        defer { ModelFamilies.forgetAllForTesting() }
        ModelFamilies.note(catalog)
        let stored = UserDefaults.standard.dictionary(forKey: ModelFamilies.storageKey) as? [String: String]
        #expect(stored?["optimus-crime"] == "Qwen4-35B-A3B-Optimus-Crime")
    }
}
