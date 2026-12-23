import CodingAgentKitApple
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct ReachReadingTests {
    @Test func everyoneAnsweringIsNoReading() {
        #expect(ReachReading.read(silent: [], answering: 3, onTailnet: true, device: .iPhone) == nil)
    }

    @Test func noTailnetAddressBlamesThisDeviceWhateverElseAnswered() {
        let reading = ReachReading.read(silent: ["arch"], answering: 2, onTailnet: false, device: .iPhone)
        #expect(reading?.suspect == .offTailnet)
        #expect(reading?.primary == .openTailscale)
        #expect(reading?.steps.map(\.action) == [.openTailscale])
    }

    @Test func everyMachineSilentAtOnceIsThisDevicesTailscale() {
        let reading = ReachReading.read(
            silent: ["arch", "macbook"], answering: 0, onTailnet: true, device: .iPhone)
        #expect(reading?.suspect == .thisDevice)
        #expect(reading?.primary == .openTailscale)
        #expect(reading?.steps.first?.action == .openTailscale)
        #expect(reading?.steps.contains { $0.action == .updateTailscale } == true)
        #expect(reading?.steps.contains { $0.action == .retry } == false)
    }

    @Test func oneSilentMachineAloneCouldBeEitherSideAndStartsWithTheSecondFix() {
        let reading = ReachReading.read(silent: ["arch"], answering: 0, onTailnet: true, device: .iPad)
        #expect(reading?.suspect == .either)
        #expect(reading?.steps.first?.action == .openTailscale)
        #expect(reading?.steps.last?.action == .retry)
        #expect(reading?.lead.contains("arch") == true)
        #expect(reading?.lead.contains("iPad") == true)
    }

    @Test func anotherMachineAnsweringClearsThisDevice() {
        let reading = ReachReading.read(silent: ["arch"], answering: 1, onTailnet: true, device: .iPhone)
        #expect(reading?.suspect == .machines)
        #expect(reading?.primary == .retry)
        #expect(reading?.steps.contains { $0.action == .updateTailscale } == false)
        #expect(reading?.steps.contains { $0.title.contains("off and on") } == false)
    }

    @Test func theTitleNamesOneMachineAndCountsMany() {
        let one = ReachReading.read(silent: ["arch"], answering: 0, onTailnet: true, device: .iPhone)
        #expect(one?.title == "arch is unreachable")
        let two = ReachReading.read(silent: ["arch", "mini"], answering: 0, onTailnet: true, device: .iPhone)
        #expect(two?.title == "2 servers are unreachable")
        #expect(two?.bannerLine == "2 servers are unreachable — tap for help")
    }

    @Test func aDeskIsToldItsOwnFix() {
        let mac = ReachReading.read(silent: ["arch", "mini"], answering: 0, onTailnet: true, device: .mac)
        #expect(mac?.deskHint(answersHere: false).contains("menu bar") == true)
        let linux = ReachReading.read(silent: ["arch", "mini"], answering: 0, onTailnet: true, device: .linux)
        #expect(linux?.deskHint(answersHere: false).contains("restart it") == true)
        let asleep = ReachReading.read(silent: ["arch"], answering: 1, onTailnet: true, device: .linux)
        #expect(asleep?.deskHint(answersHere: false).contains("asleep") == true)
    }

    private static func machine(_ name: String, at host: String) throws -> ConnectionProfile {
        ConnectionProfile(
            id: name, name: name, backend: .claudeCode, baseURL: try #require(URL(string: "http://\(host):4098")))
    }

    private static func hint(
        _ silent: [String], of servers: [ConnectionProfile], _ isOnTailnet: @Sendable () -> Bool = { true }
    ) async -> String? {
        await ReachReading.deskHint(silent: silent, of: servers, device: .mac, isOnTailnet: isOnTailnet)
    }

    /// A server on the desk itself answers over loopback, whatever Tailscale does.
    @Test func aServerOnTheDeskNeitherAccusesTailscaleNorClearsIt() async throws {
        let desk = try Self.machine("This Mac", at: "127.0.0.1")
        let arch = try Self.machine("arch", at: "192.0.2.7")
        let mini = try Self.machine("mini", at: "192.0.2.8")

        #expect(await Self.hint([], of: [desk, arch, mini]) == nil)
        let stopped = await Self.hint(["This Mac"], of: [desk, arch]) {
            Issue.record("nobody has to ask Tailscale about this computer")
            return false
        }
        #expect(stopped?.contains("restart the Mac") == true)
        #expect(await Self.hint(["arch"], of: [desk, arch])?.contains("Tailscale on this Mac has stalled") == true)

        let both = await Self.hint(["This Mac", "arch"], of: [desk, arch, mini])?.split(separator: "\n")
        #expect(both?.first == "Your other machines answer, so these are likely asleep or offline.")
        #expect(both?.last?.hasPrefix("The server on this Mac has stopped") == true)
        let off = await Self.hint(["This Mac", "arch"], of: [desk, arch, mini]) { false }?.split(separator: "\n")
        #expect(off?.first == "Tailscale is off on this Mac.")

        let others = await Self.hint(["arch", "mini"], of: [desk, arch, mini])
        #expect(others?.hasPrefix("None of your other machines answer") == true)
        let all = await Self.hint(["This Mac", "arch", "mini"], of: [desk, arch, mini])
        #expect(all?.hasPrefix("None of your machines answer") == true)
    }

    /// Two servers may go by one name, and a machine of the demo is nobody's to restart.
    @Test func aNameSharedWithAnotherMachineIsNotTheDesk() async throws {
        let desk = try Self.machine("arch", at: "localhost")
        let arch = try Self.machine("arch", at: "192.0.2.7")
        #expect(await Self.hint(["arch"], of: [desk, arch])?.contains("Tailscale on this Mac has stalled") == true)

        let demo = ConnectionProfile(
            id: DemoWorld.profilePrefix + "studio", name: "studio", backend: .claudeCode, baseURL: arch.baseURL)
        #expect(await Self.hint(["arch"], of: [arch, demo])?.contains("Tailscale on this Mac has stalled") == true)
        #expect(await Self.hint([ServerLabel.display(demo)], of: [arch, demo]) == nil)
    }

    /// A list asks every ten seconds for as long as the tailnet is off, and each lookup is a request. The name
    /// is longer than one may be, so no network is asked about it here.
    @Test(.timeLimit(.minutes(1))) func aNameThatDoesNotResolveIsLeftAloneForAWhile() async {
        let name = UUID().uuidString + String(repeating: "x", count: 64)
        await MachineAddresses.learn([name], holding: ["192.0.2.1"])?.value
        #expect(MachineAddresses.learn([name], holding: ["192.0.2.1"]) == nil)
        #expect(!MachineAddresses.isThisComputer(knownAs: name))
        let withTheTailnetBack = MachineAddresses.learn([name], holding: ["192.0.2.1", "100.64.0.9"])
        #expect(withTheTailnetBack != nil)
        await withTheTailnetBack?.value
    }

    /// Spelled so that only looking it up tells it is this computer (127.0.0.1 as one number), and looked up
    /// without a network. The server was silent from the first listing on, which is the one that has it
    /// looked up.
    @Test(.timeLimit(.minutes(1))) func aDeskIsKnownByItsOtherNamesThoughItNeverAnswered() async throws {
        let other = "2130706433"
        let servers = [try Self.machine("desk", at: other), try Self.machine("arch", at: "192.0.2.7")]
        #expect(!MachineAddresses.isLoopback(other))
        #expect(await Self.hint(["desk"], of: servers) != nil)
        while !MachineAddresses.isThisComputer(knownAs: other) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await Self.hint(["desk"], of: servers)?.hasPrefix("The server on this Mac has stopped") == true)
    }
}
