import Foundation
import Testing

@testable import TailscodeCore

@Suite("Pro steering")
struct ProSteeringTests {
    @Test("An iPhone download before the 2.0 build keeps steering, and one from it on is gated")
    func iPhoneBuilds() {
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "1", originalPlatformIsMac: false))
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "278", originalPlatformIsMac: false))
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "299", originalPlatformIsMac: nil))
        #expect(!ProSteering.startedBeforeGate(originalAppVersion: "300", originalPlatformIsMac: false))
        #expect(!ProSteering.startedBeforeGate(originalAppVersion: "412", originalPlatformIsMac: nil))
    }

    @Test("The iPhone and iPad build is checked against the build the gate reads, so a 2.0 below it cannot be made")
    func buildCheckNamesTheGatedBuild() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let check = try String(contentsOf: root.appendingPathComponent("scripts/steer-gate-check.sh"), encoding: .utf8)
        #expect(check.contains("FIRST_GATED_BUILD=\(ProSteering.firstGatedBuild)\n"))
        #expect(check.contains("FIRST_GATED_MAJOR=\(ProSteering.firstGatedMarketingVersion.prefix(1))\n"))
        let project = try String(contentsOf: root.appendingPathComponent("project.yml"), encoding: .utf8)
        #expect(project.contains("\"$SRCROOT/scripts/steer-gate-check.sh\""))
    }

    @Test("A Mac download is read by its marketing version, padded with zeroes")
    func macVersions() {
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "1.84", originalPlatformIsMac: true))
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "1.84.1", originalPlatformIsMac: nil))
        #expect(!ProSteering.startedBeforeGate(originalAppVersion: "2.0", originalPlatformIsMac: true))
        #expect(!ProSteering.startedBeforeGate(originalAppVersion: "2.0.0", originalPlatformIsMac: true))
        #expect(!ProSteering.startedBeforeGate(originalAppVersion: "2.1", originalPlatformIsMac: nil))
    }

    @Test("A Mac running an iPhone download reads its build number")
    func universalPurchase() {
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "245", originalPlatformIsMac: false))
        #expect(!ProSteering.startedBeforeGate(originalAppVersion: "301", originalPlatformIsMac: false))
    }

    @Test("A version that cannot be read, sandbox's 1.0 on an iPhone included, never takes steering away")
    func unreadable() {
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "", originalPlatformIsMac: false))
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "1.0", originalPlatformIsMac: false))
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "300a", originalPlatformIsMac: false))
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "beta", originalPlatformIsMac: true))
        #expect(ProSteering.startedBeforeGate(originalAppVersion: "2..0", originalPlatformIsMac: true))
    }

    @Test("Only a gated copy without Pro, its week, the demo or a store is refused")
    func allows() {
        #expect(!ProSteering.allows(hasProAccess: false, sellsPro: true, demo: false, startedBeforeGate: false))
        #expect(ProSteering.allows(hasProAccess: true, sellsPro: true, demo: false, startedBeforeGate: false))
        #expect(ProSteering.allows(hasProAccess: false, sellsPro: false, demo: false, startedBeforeGate: false))
        #expect(ProSteering.allows(hasProAccess: false, sellsPro: true, demo: true, startedBeforeGate: false))
        #expect(ProSteering.allows(hasProAccess: false, sellsPro: true, demo: false, startedBeforeGate: true))
        #expect(ProSteering.allows(hasProAccess: false, sellsPro: true, demo: false, startedBeforeGate: nil))
    }

    @Test("The perks lead with steering only for a copy whose steering is part of Pro")
    func perks() {
        #expect(ProOffer.perks(steering: true).first == ProSteering.perk)
        #expect(!ProOffer.perks().contains(ProSteering.perk))
    }
}
