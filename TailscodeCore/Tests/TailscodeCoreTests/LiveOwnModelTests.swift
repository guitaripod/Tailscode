#if os(Linux)
    import Foundation
    import Testing

    @testable import TailscodeCore

    #if canImport(FoundationNetworking)
        import FoundationNetworking
    #endif

    /// Tailscode's own model set up for real on this computer, as a service of the person's session: fetched, started,
    /// asked, lent to the tailnet, and taken away with nothing left behind.
    ///
    /// `TAILSCODE_LIVE_OWN_MODEL=<folder> swift test --filter LiveOwnModel`. About 1.3 GB arrives in the folder and is
    /// gone again at the end. `_HOLD` is how many seconds it stays lent, for another device to ask it.
    @Suite("Tailscode's own model on this computer")
    struct LiveOwnModelTests {
        static let environment = ProcessInfo.processInfo.environment

        @Test("It sets up, tells, lends and leaves nothing", .enabled(if: environment["TAILSCODE_LIVE_OWN_MODEL"] != nil))
        func wholeLife() async throws {
            let folder = URL(fileURLWithPath: try #require(Self.environment["TAILSCODE_LIVE_OWN_MODEL"])).appendingPathComponent("Own model")
            let home = FileManager.default.homeDirectoryForCurrentUser
            let units = home.appendingPathComponent(".config/systemd/user", isDirectory: true)
            let system = OwnModelSystem()
            let desk = OwnModelDesk(folder: folder, units: units, hands: system)
            let started = Date()
            desk.setUp(lends: false)
            try await Self.wait(desk, 400) { $0.isReady }
            print("OWN ready after \(Int(Date().timeIntervalSince(started))) s: \(desk.state)")
            let said = await system.run(
                ["systemctl", "--user", "show", OwnModelLaunch.service, "-p", "ActiveState,Nice,CPUWeight,IOSchedulingClass,MemoryCurrent,UnitFileState"],
                within: 20)
            print("OWN service \(said.output.replacingOccurrences(of: "\n", with: " "))")
            #expect(said.output.contains("ActiveState=active") && said.output.contains("Nice=15"))
            let asked = Date()
            let gist = await NeuralGistSample.write(helper: OwnModel.candidate().helper(chosenByHand: true))
            print("OWN told in \(Date().timeIntervalSince(asked)) s: \(gist.map(NeuralGistSample.line) ?? "nothing")")
            #expect(gist != nil)
            if desk.canLend {
                desk.setLends(true)
                try await Self.wait(desk, 60) { if case .ready(let ready) = $0 { ready.lends == true } else { false } }
                let hold = Self.environment["TAILSCODE_LIVE_OWN_MODEL_HOLD"].flatMap(Double.init) ?? 0
                print("OWN lent")
                try await Task.sleep(for: .seconds(hold))
            }
            desk.remove()
            try await Self.wait(desk, 60) { if case .absent = $0 { true } else { false } }
            let left = try FileManager.default.contentsOfDirectory(atPath: units.path).filter { $0.hasPrefix("tailscode-model") }
            #expect(left.isEmpty)
            #expect(!FileManager.default.fileExists(atPath: folder.path))
            #expect(await !system.answers())
        }

        private static func wait(_ desk: OwnModelDesk, _ seconds: Double, _ done: (OwnModelState) -> Bool) async throws {
            for _ in 0..<Int(seconds * 4) {
                if done(desk.state) { return }
                try await Task.sleep(for: .milliseconds(250))
            }
            Issue.record("it stayed at \(desk.state)")
        }
    }
#endif
