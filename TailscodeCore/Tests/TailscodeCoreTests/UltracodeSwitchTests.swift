import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("The ultracode switch")
struct UltracodeSwitchTests {
    @Test("the level is the chat's, so one chat at ultracode never words another chat's prompt")
    func perChat() {
        let high = "high"
        let ultracode = Ultracode.effortLevel
        #expect(UltracodeSwitch.prompt("count the files", effort: ultracode) == "count the files\n\nultracode")
        #expect(UltracodeSwitch.prompt("count the files", effort: high) == "count the files")
        #expect(UltracodeSwitch.prompt("count the files", effort: nil) == "count the files")
    }

    @Test("the switch is offered only where the agent answers the word")
    func support() {
        #expect(UltracodeSwitch.supports(.openCode))
        #expect(UltracodeSwitch.supports(.omp))
        #expect(UltracodeSwitch.supports(.claudeCode) == false)
    }

    @Test("a bridge that hosts opencode, Oh My Pi or DeepSeek Harness answers the word for their models and for no other")
    func hostedSupport() {
        #expect(UltracodeSwitch.supports(.claudeCode, hostedBy: "opencode"))
        #expect(UltracodeSwitch.supports(.claudeCode, hostedBy: "omp"))
        #expect(UltracodeSwitch.supports(.claudeCode, hostedBy: "deepseek-harness"))
        #expect(UltracodeSwitch.supports(.claudeCode, hostedBy: "codex") == false)
        #expect(UltracodeSwitch.supports(.claudeCode, hostedBy: "anthropic") == false)
        #expect(UltracodeSwitch.supports(.claudeCode, hostedBy: nil) == false)
        #expect(UltracodeSwitch.supports(nil, hostedBy: "opencode"))
        #expect(UltracodeSwitch.supports(nil, hostedBy: "deepseek-harness"))
        #expect(UltracodeSwitch.supports(.openCode, hostedBy: nil))
    }

    private static let claudeLevels = ["low", "medium", "high", "xhigh", "max", "ultracode"]
    private static let bridgeCatalog = [
        ModelInfo(id: "opus", name: "Opus", providerID: "anthropic"),
        ModelInfo(
            id: "opencode-go/deepseek-v4.1-flash", name: "opencode-go/DeepSeek V4.1 Flash", providerID: "opencode",
            variants: ["low", "high", "max", "default"], agentName: "opencode"),
        ModelInfo(
            id: "deepseek/deepseek-flash", name: "DeepSeek-V4.1-Flash", providerID: "omp",
            variants: ["off", "auto", "low", "medium", "xhigh"], agentName: "Oh My Pi"),
        ModelInfo(id: "local/quiet", name: "Quiet", providerID: "omp", agentName: "Oh My Pi"),
        ModelInfo(
            id: "gpt-5.5", name: "GPT-5.5", providerID: "codex", variants: ["low", "high"], agentName: "Codex"),
        ModelInfo(id: "gpt-5.5-mini", name: "GPT-5.5 mini", providerID: "codex", agentName: "Codex"),
        ModelInfo(
            id: #"["deepseek-official","deepseek-flash"]"#, name: "DeepSeek-V4.1-Flash",
            providerID: "deepseek-harness", variants: ["off", "low", "high", "max"],
            agentName: "DeepSeek Harness"),
    ]

    private static let deepseekID = #"["deepseek-official","deepseek-flash"]"#

    private func ladder(_ providerID: String, _ modelID: String, host: String? = nil) -> [String] {
        ModelEffort.ladder(
            models: Self.bridgeCatalog, selection: ModelSelection(providerID: providerID, modelID: modelID),
            agent: .claudeCode, agentOptions: Self.claudeLevels, host: host)
    }

    @Test("on one bridge the level follows the chat's model: every opencode and Oh My Pi model keeps it")
    func ladderOnABridge() {
        #expect(ladder("opencode", "opencode-go/deepseek-v4.1-flash") == ["low", "high", "max", "default", "ultracode"])
        #expect(ladder("omp", "deepseek/deepseek-flash") == ["off", "auto", "low", "medium", "xhigh", "ultracode"])
        #expect(ladder("omp", "local/quiet") == ["ultracode"])
        #expect(ladder("deepseek-harness", Self.deepseekID) == ["off", "low", "high", "max", "ultracode"])
        #expect(ladder("anthropic", "opus") == Self.claudeLevels)
    }

    @Test("a model named only by the session record is placed by the catalog, and by the chat's agent without one")
    func ladderForARecordedModel() {
        #expect(
            ladder(ActiveModel.unknownDoor, "opencode-go/deepseek-v4.1-flash")
                == ["low", "high", "max", "default", "ultracode"])
        let unlisted = ModelEffort.ladder(
            models: [], selection: ModelSelection(providerID: ActiveModel.unknownDoor, modelID: "opencode-go/new"),
            agent: .claudeCode, agentOptions: [], host: "opencode")
        #expect(unlisted == ["ultracode"])
    }

    @Test("an agent that does not answer the word is never offered it, not even through Claude Code's ladder")
    func ladderElsewhere() {
        #expect(ladder("codex", "gpt-5.5") == ["low", "high"])
        #expect(ladder("codex", "gpt-5.5-mini") == [])
        #expect(
            ModelEffort.options(models: Self.bridgeCatalog, modelID: "gpt-5.5-mini", agentOptions: Self.claudeLevels)
                == [])
    }

    @Test("a hosted model at ultracode is asked for the hottest level it takes while the word travels")
    func sendingOnABridge() {
        let deepseek = ladder("opencode", "opencode-go/deepseek-v4.1-flash")
        #expect(UltracodeSwitch.sending("ultracode", options: deepseek) == "max")
        #expect(UltracodeSwitch.sending("ultracode", options: ladder("omp", "deepseek/deepseek-flash")) == "xhigh")
        #expect(UltracodeSwitch.sending("ultracode", options: ladder("omp", "local/quiet")) == nil)
        #expect(UltracodeSwitch.sending("ultracode", options: ladder("deepseek-harness", Self.deepseekID)) == "max")
        #expect(UltracodeSwitch.prompt("count the files", effort: "ultracode") == "count the files\n\nultracode")
    }

    @Test("the word follows every prompt sent at ultracode, and only prompts")
    func prompting() {
        #expect(UltracodeSwitch.prompt("/compact", effort: Ultracode.effortLevel) == "/compact")
        #expect(
            UltracodeSwitch.prompt("ultracode: already worded", effort: Ultracode.effortLevel)
                == "ultracode: already worded")
        #expect(
            UltracodeSwitch.prompt("ultracode at the end", effort: Ultracode.effortLevel)
                == "ultracode at the end")
        #expect(
            UltracodeSwitch.prompt("plan the move\nkeep the order", effort: Ultracode.effortLevel)
                == "plan the move\nkeep the order\n\nultracode")
    }

    @Test("a machine with no ultracode level is asked for its hottest one while the word travels")
    func sending() {
        #expect(UltracodeSwitch.sending("ultracode", options: ["low", "high", "max"]) == "max")
        #expect(UltracodeSwitch.sending("high", options: ["low", "high", "max"]) == "high")
        #expect(UltracodeSwitch.sending(nil, options: ["low", "high"]) == nil)
    }
}
