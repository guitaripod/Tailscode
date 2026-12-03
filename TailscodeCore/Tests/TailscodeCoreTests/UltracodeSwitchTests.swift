import Foundation
import Testing

@testable import TailscodeCore

@Suite("The ultracode switch")
struct UltracodeSwitchTests {
    @Test("the level is the chat's, so one chat at ultracode never words another chat's prompt")
    func perChat() {
        let high = "high"
        let ultracode = Ultracode.effortLevel
        #expect(UltracodeSwitch.prompt("count the files", effort: ultracode) == "ultracode: count the files")
        #expect(UltracodeSwitch.prompt("count the files", effort: high) == "count the files")
        #expect(UltracodeSwitch.prompt("count the files", effort: nil) == "count the files")
    }

    @Test("the switch is offered only where the agent answers the word")
    func support() {
        #expect(UltracodeSwitch.supports(.openCode))
        #expect(UltracodeSwitch.supports(.omp))
        #expect(UltracodeSwitch.supports(.claudeCode) == false)
    }

    @Test("the word leads every prompt sent at ultracode, and only prompts")
    func prompting() {
        #expect(UltracodeSwitch.prompt("/compact", effort: Ultracode.effortLevel) == "/compact")
        #expect(
            UltracodeSwitch.prompt("ultracode: already worded", effort: Ultracode.effortLevel)
                == "ultracode: already worded")
    }

    @Test("a machine with no ultracode level is asked for its hottest one while the word travels")
    func sending() {
        #expect(UltracodeSwitch.sending("ultracode", options: ["low", "high", "max"]) == "max")
        #expect(UltracodeSwitch.sending("high", options: ["low", "high", "max"]) == "high")
        #expect(UltracodeSwitch.sending(nil, options: ["low", "high"]) == nil)
    }
}
