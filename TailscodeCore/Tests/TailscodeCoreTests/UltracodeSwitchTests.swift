import Foundation
import Testing

@testable import TailscodeCore

@Suite("The ultracode switch")
struct UltracodeSwitchTests {
    private func fresh() -> UserDefaults {
        let name = "ultracode-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("a machine nobody has pressed reads as off")
    func offByDefault() {
        let defaults = fresh()
        #expect(UltracodeSwitch.isOn(serverID: "macbook", defaults: defaults) == false)
    }

    @Test("a press is remembered per machine, so the phone follows the Mac")
    func perServer() {
        let defaults = fresh()
        #expect(UltracodeSwitch.toggle(serverID: "macbook", defaults: defaults))
        #expect(UltracodeSwitch.isOn(serverID: "macbook", defaults: defaults))
        #expect(UltracodeSwitch.isOn(serverID: "arch", defaults: defaults) == false)
        #expect(UltracodeSwitch.toggle(serverID: "macbook", defaults: defaults) == false)
        #expect(UltracodeSwitch.isOn(serverID: "macbook", defaults: defaults) == false)
    }

    @Test("the switch is offered only where the agent answers the word")
    func support() {
        #expect(UltracodeSwitch.supports(.openCode))
        #expect(UltracodeSwitch.supports(.omp))
        #expect(UltracodeSwitch.supports(.claudeCode) == false)
    }

    @Test("the word leads every prompt while it is on, and only prompts")
    func prompting() {
        #expect(UltracodeSwitch.prompt("count the files", on: false) == "count the files")
        #expect(UltracodeSwitch.prompt("count the files", on: true) == "ultracode: count the files")
        #expect(UltracodeSwitch.prompt("/compact", on: true) == "/compact")
        #expect(
            UltracodeSwitch.prompt("ultracode: already worded", on: true)
                == "ultracode: already worded")
    }

    @Test("the picker says which way the switch is set")
    func details() {
        #expect(UltracodeSwitch.details(on: false).hasPrefix("Every prompt"))
        #expect(UltracodeSwitch.details(on: true).hasPrefix("On:"))
    }
}
