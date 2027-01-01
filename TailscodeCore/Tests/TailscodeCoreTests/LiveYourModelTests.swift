import Foundation
import Testing

@testable import TailscodeCore

/// Runs only against model servers that are really up, and asks each every way the app asks:
/// `TAILSCODE_LIVE_MODELS='http://127.0.0.1:11434|qwen3.5:4b,http://127.0.0.1:8081|my-model' swift test --filter LiveYourModelTests`.
/// Servers disagree on the word that stops a model from thinking, which no stub can tell.
@Suite("Your model on real servers")
struct LiveYourModelTests {
    static let helpers: [ImageGenHelper] = (ProcessInfo.processInfo.environment["TAILSCODE_LIVE_MODELS"] ?? "")
        .split(separator: ",").compactMap { entry in
            let parts = entry.split(separator: "|").map(String.init)
            return parts.count == 2 ? ImageGenHelper(address: parts[0], model: parts[1]) : nil
        }

    @Test("It proves, tells a turn and writes a brief", arguments: helpers)
    func answers(_ helper: ImageGenHelper) async throws {
        let proof = try await YourModelProving.prove(helper)
        #expect(!proof.text.isEmpty)
        let gist = await NeuralGistSample.write(helper: helper)
        #expect(gist != nil)
        let brief = try await ImageGenEnhancer(helper: helper).enhance("a lighthouse in a storm")
        #expect(brief.prompt.split(separator: " ").count > 20)
        #expect(!brief.prompt.contains("rewritten_prompt"))
        print("LIVE", helper.model, proof.line, "|", gist?.title ?? "-", "|", brief.prompt.prefix(80))
    }
}
