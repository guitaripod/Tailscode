#if os(Linux)
    import Foundation
    import FoundationNetworking
    import Testing

    @testable import TailscodeCore

    /// A publisher that gives the stretch it is asked for, can drop the line, and sends the first ask on to where the
    /// file lies.
    private final class RangeServer: URLProtocol, @unchecked Sendable {
        private static let lock = NSLock()
        nonisolated(unsafe) private static var files: [String: Data] = [:]
        nonisolated(unsafe) private static var refusals: [String: Int] = [:]
        nonisolated(unsafe) private static var asked: [String: [String]] = [:]

        static func serve(_ data: Data, as host: String, refusing count: Int = 0) -> URL {
            lock.withLock {
                files[host] = data
                refusals[host] = count
                asked[host] = []
            }
            return URL(string: "http://\(host)/model.gguf")!
        }

        static func ranges(_ host: String) -> [String] { lock.withLock { asked[host] ?? [] } }

        static func session() -> URLSession {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [RangeServer.self]
            return URLSession(configuration: configuration)
        }

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}

        override func startLoading() {
            guard let url = request.url, let host = url.host, let range = request.value(forHTTPHeaderField: "Range") else { return }
            let bounds = range.dropFirst(6).split(separator: "-").compactMap { Int($0) }
            let (file, refuses) = Self.lock.withLock { () -> (Data, Bool) in
                Self.asked[host, default: []].append(range)
                let left = Self.refusals[host] ?? 0
                Self.refusals[host] = max(0, left - 1)
                return (Self.files[host] ?? Data(), left > 0)
            }
            let status = refuses ? 503 : 206
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: refuses ? Data() : file.subdata(in: bounds[0]..<min(bounds[1] + 1, file.count)))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    /// Hands that put nothing on the computer and remember what they were asked to do.
    private final class FakeHands: OwnModelHands, @unchecked Sendable {
        private let lock = NSLock()
        private var commands: [[String]] = []
        private var up = false
        let hasServices: Bool
        let proxy: String? = "/usr/lib/systemd/systemd-socket-proxyd"
        let addresses: Set<String>
        let devices: String
        let runs: Bool
        /// The session has a place for services and no manager answers in it.
        let refusesServices: Bool

        init(
            services: Bool = true, tailnet: Bool = true, devices: String = "", runs: Bool = true, refusesServices: Bool = false
        ) {
            hasServices = services
            self.refusesServices = refusesServices
            addresses = tailnet ? ["127.0.0.1", "100.101.102.103", "192.168.1.7"] : ["127.0.0.1"]
            self.devices = devices
            self.runs = runs
        }

        var said: [String] { lock.withLock { commands.map { $0.joined(separator: " ") } } }

        func run(_ command: [String], within seconds: Double) async -> (status: Int32, output: String) {
            lock.withLock {
                commands.append(command)
                if command.first == "systemctl", refusesServices { return }
                if command.contains("restart"), command.contains(OwnModelLaunch.service) { up = true }
                if command.contains("--now"), command.contains(OwnModelLaunch.service) { up = false }
            }
            if command.first == "tar" {
                let folder = URL(fileURLWithPath: command[4])
                for name in ["llama-server", "libggml.so.0", "llama-bench", "LICENSE"] {
                    FileManager.default.createFile(
                        atPath: folder.appendingPathComponent(name).path, contents: Data("x".utf8),
                        attributes: [.posixPermissions: 0o755])
                }
            }
            if command.first == "systemctl", refusesServices { return (1, "Failed to connect to bus") }
            if command.contains("--list-devices") { return (runs ? 0 : 127, runs ? devices : "GLIBC_2.38 not found") }
            return (0, "")
        }

        func hold(_ command: [String]) throws {
            lock.withLock {
                commands.append(["hold"] + command)
                up = true
            }
        }

        func letGo() { lock.withLock { up = false } }
        func answers() async -> Bool { lock.withLock { up } }
        func warm() async { lock.withLock { commands.append(["warm"]) } }
    }

    /// Writes a file a piece at a time, as far as it is let, and goes on from what is there.
    private final class SlowFetcher: OwnModelFetching, @unchecked Sendable {
        private let lock = NSLock()
        private var gate = true
        let contents: [String: Data]

        init(_ contents: [String: Data]) { self.contents = contents }

        var isHeld: Bool {
            get { lock.withLock { !gate } }
            set { lock.withLock { gate = !newValue } }
        }

        func fetch(_ file: OwnModelFile, to part: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
            let all = contents[file.name]!
            var here = (try? Data(contentsOf: part)) ?? Data()
            while here.count < all.count {
                while isHeld, file.name == "model.gguf", here.count >= all.count / 2 { try await Task.sleep(for: .milliseconds(5)) }
                try Task.checkCancellation()
                here = all.prefix(here.count + max(1, all.count / 4))
                try here.write(to: part)
                progress(Int64(here.count))
            }
        }
    }

    extension DeviceStores {
        @Suite("Tailscode's own model, set up in one press")
        struct OwnModelTests {
            static let engine = Data("engine".utf8)
            static let model = Data(repeating: 7, count: 4_000)
            static let plenty = OwnModelHost(
                machine: "x86_64", memory: 16_000_000_000, freeDisk: 90_000_000_000, library: "2.39", processors: 12)

            private static func sum(_ data: Data) -> String {
                let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try! data.write(to: file)
                defer { try? FileManager.default.removeItem(at: file) }
                return SpeechPackStore.sha256(of: file)!
            }

            private static func release(damaged: Bool = false) -> OwnModelRelease {
                let nowhere = URL(string: "http://nowhere.invalid/x")!
                return OwnModelRelease(
                    version: "1",
                    engine: OwnModelFile(name: "engine.tar.gz", url: nowhere, bytes: Int64(engine.count), sha256: sum(engine)),
                    model: OwnModelFile(
                        name: "model.gguf", url: nowhere, bytes: Int64(model.count), sha256: damaged ? String(repeating: "0", count: 64) : sum(model)))
            }

            private struct Rig {
                let desk: OwnModelDesk
                let hands: FakeHands
                let fetcher: SlowFetcher
                let root: URL

                var files: [String] {
                    ((try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("data").path)) ?? []).sorted()
                }

                func unit(_ name: String) -> String? {
                    try? String(contentsOf: root.appendingPathComponent("units/\(name)"), encoding: .utf8)
                }

                func again(_ hands: FakeHands? = nil) -> Rig { DeviceStores.OwnModelTests.rig(hands ?? self.hands, root: root) }
            }

            private static func rig(
                _ hands: FakeHands = FakeHands(), damaged: Bool = false, host: OwnModelHost = plenty, root: URL? = nil
            ) -> Rig {
                let root = root ?? FileManager.default.temporaryDirectory.appendingPathComponent("own-model-\(UUID().uuidString)")
                let fetcher = SlowFetcher(["engine.tar.gz": engine, "model.gguf": model])
                let desk = OwnModelDesk(
                    folder: root.appendingPathComponent("data"), units: root.appendingPathComponent("units"), fetcher: fetcher,
                    hands: hands, release: release(damaged: damaged), host: { host })
                return Rig(desk: desk, hands: hands, fetcher: fetcher, root: root)
            }

            private func settled(_ desk: OwnModelDesk, _ done: @escaping @Sendable (OwnModelState) -> Bool) async -> Bool {
                await waitUntil { done(desk.state) }
            }

            @Test func aSessionThatRefusesAServiceRunsItInTheApp() async {
                let rig = Self.rig(FakeHands(refusesServices: true))
                defer { try? FileManager.default.removeItem(at: rig.root) }
                rig.desk.setUp(lends: true)
                #expect(await settled(rig.desk) { $0.isReady })
                #expect(rig.hands.said.contains { $0.hasPrefix("hold ") })
                #expect(rig.unit(OwnModelLaunch.service) == nil)
                #expect(!rig.desk.canLend)
                guard case .ready(let ready) = rig.desk.state else { return }
                #expect(ready.lends == nil)
                rig.desk.remove()
                #expect(await settled(rig.desk) { $0 == .absent })
                #expect(await !rig.hands.answers())
            }

            @Test func aDownloadGoesOnWhereItWasAndOutlivesALostLine() async throws {
                let file = Data((0..<5_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
                let url = RangeServer.serve(file, as: "publisher", refusing: 2)
                let part = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: part) }
                try file.prefix(1_000_000).write(to: part)
                let pinned = OwnModelFile(name: "m", url: url, bytes: Int64(file.count), sha256: "")
                let fetcher = OwnModelFetcher(session: RangeServer.session(), waits: [0.01, 0.01, 0.01])
                try await fetcher.fetch(pinned, to: part) { _ in }
                #expect(try Data(contentsOf: part) == file)
                #expect(RangeServer.ranges("publisher").first == "bytes=1000000-3097151")
                #expect(RangeServer.ranges("publisher").prefix(3).allSatisfy { $0 == "bytes=1000000-3097151" })
                let gone = OwnModelFile(
                    name: "m", url: RangeServer.serve(file, as: "gone", refusing: 99), bytes: Int64(file.count), sha256: "")
                await #expect(throws: OwnModelFailure.offline) { try await fetcher.fetch(gone, to: part.appendingPathExtension("x")) { _ in } }
                try? FileManager.default.removeItem(at: part.appendingPathExtension("x"))
            }

            @Test func aStretchGrowsWhileItLandsQuicklyAndShrinksWhileItDoesNot() {
                #expect(OwnModelFetcher.next(2 << 20, took: 0.1) == 4 << 20)
                #expect(OwnModelFetcher.next(OwnModelFetcher.largest, took: 0.1) == OwnModelFetcher.largest)
                #expect(OwnModelFetcher.next(8 << 20, took: 1.2) == 8 << 20)
                #expect(OwnModelFetcher.next(8 << 20, took: 9) == 4 << 20)
                #expect(OwnModelFetcher.next(OwnModelFetcher.smallest, took: 60) == OwnModelFetcher.smallest)
            }

            @Test func aComputerThatCannotRunItIsToldWhy() throws {
                let release = try #require(OwnModelRelease.current(for: "x86_64"))
                #expect(OwnModelRelease.current(for: "aarch64") != nil && OwnModelRelease.current(for: "riscv64") == nil)
                func with(_ change: (inout OwnModelHost) -> Void) -> OwnModelHost.Unfit? {
                    var host = Self.plenty
                    change(&host)
                    return host.unfit(for: release)
                }
                #expect(with { _ in } == nil)
                #expect(Self.plenty.unfit(for: nil) == .processor)
                #expect(with { $0.memory = 2_000_000_000 } == .memory)
                #expect(with { $0.library = "2.31" } == .system && with { $0.library = nil } == .system)
                #expect(with { $0.library = "3.0" } == nil)
                #expect(with { $0.freeDisk = 1_500_000_000 } == .disk(needs: release.bytes + OwnModelHost.roomLeft))
                var tight = Self.plenty
                tight.freeDisk = 1_500_000_000
                #expect(tight.unfit(for: release, here: 1_200_000_000) == nil, "what has arrived needs no more room")
            }

            @Test func itRunsOnTheLargestRealGraphicsAndNeverOnPretendOnes() {
                let list = """
                    Available devices:
                      Vulkan0: Intel(R) UHD Graphics 770 (RPL-S) (63990 MiB, 57591 MiB free)
                      Vulkan1: NVIDIA RTX PRO 6000 Blackwell (97887 MiB, 3313 MiB free)
                      Vulkan2: llvmpipe (LLVM 21.1.8, 256 bits) (128000 MiB, 128000 MiB free)
                    """
                let found = OwnModelGraphics.read(list)
                #expect(found.map(\.id) == ["Vulkan0", "Vulkan1", "Vulkan2"])
                #expect(found.first?.name == "Intel(R) UHD Graphics 770 (RPL-S)" && found.first?.megabytes == 63_990)
                #expect(OwnModelGraphics.best(of: found)?.id == "Vulkan1")
                #expect(OwnModelGraphics.best(of: [found[2]]) == nil)
                #expect(OwnModelGraphics.best(of: [OwnModelGraphics(id: "Vulkan0", name: "GT 710", megabytes: 980)]) == nil)
                #expect(OwnModelGraphics.read("Available devices:\n").isEmpty)
            }

            @Test func theServiceStaysOutOfTheWayAndAnswersOnlyHere() {
                let words = OwnModelLaunch.arguments(
                    model: "/home/a b/50%/m.gguf", graphics: OwnModelGraphics(id: "Vulkan0", name: "RTX", megabytes: 8_000), processors: 16)
                let unit = OwnModelLaunch.unit(engine: "/opt/llama-server", arguments: words)
                #expect(unit.contains("--model \"/home/a b/50%%/m.gguf\" --alias tailscode --host 127.0.0.1 --port 8465"))
                #expect(unit.contains("--cache-ram 0") && unit.contains("--no-slots") && unit.contains("--offline"))
                #expect(unit.contains("Nice=15") && unit.contains("IOSchedulingClass=idle") && unit.contains("--device Vulkan0"))
                let plain = OwnModelLaunch.arguments(model: "m", graphics: nil, processors: 32)
                #expect(plain.contains("none") && plain.joined(separator: " ").contains("--threads 8"))
                #expect(OwnModelLaunch.threads(of: 2) == 2 && OwnModelLaunch.threads(of: 8) == 4)
            }

            @Test func onePressFetchesChecksAndStartsIt() async throws {
                let rig = Self.rig(FakeHands(devices: "  Vulkan0: GeForce RTX 4070 (12282 MiB, 11000 MiB free)"))
                defer { try? FileManager.default.removeItem(at: rig.root) }
                rig.desk.open()
                #expect(await settled(rig.desk) { $0 == .absent })
                rig.desk.setUp(lends: true)
                #expect(await settled(rig.desk) { $0.isReady })
                let filed = YourModelStore.current()
                #expect(filed?.model == OwnModel.alias && filed?.isChosenByHand == true && filed?.label == OwnModel.name)
                #expect(rig.desk.state == .ready(OwnModelReady(graphics: "GeForce RTX 4070", lends: true, bytes: 4_000)))
                #expect(rig.files.count == 3 && rig.files.contains("installed.json"))
                let engine = try #require(rig.files.first { $0.hasPrefix("engine-") })
                let kept = try FileManager.default.contentsOfDirectory(atPath: rig.root.appendingPathComponent("data/\(engine)").path)
                #expect(Set(kept) == ["llama-server", "libggml.so.0", "LICENSE"])
                #expect(rig.unit(OwnModelLaunch.service)?.contains("--device Vulkan0") == true)
                #expect(rig.unit("tailscode-model-lend.socket")?.contains("ListenStream=100.101.102.103:8465") == true)
                rig.desk.setLends(false)
                #expect(await waitUntil { rig.unit("tailscode-model-lend.socket") == nil })
                rig.desk.remove()
                #expect(await settled(rig.desk) { $0 == .absent })
                #expect(rig.files.isEmpty && rig.unit(OwnModelLaunch.service) == nil && YourModelStore.current() == nil)
            }

            @Test func aPausedDownloadGoesOnInTheNextLaunchOnlyWhenItWasNotPaused() async throws {
                let first = Self.rig()
                defer { try? FileManager.default.removeItem(at: first.root) }
                first.fetcher.isHeld = true
                first.desk.setUp(lends: false)
                #expect(await settled(first.desk) { state in
                    if case .fetching(let download) = state { return download.done >= 2_000 }
                    return false
                })
                first.desk.pause()
                guard case .paused(let stopped) = first.desk.state else {
                    Issue.record("it did not pause: \(first.desk.state)")
                    return
                }
                let second = first.again()
                second.desk.open()
                #expect(await settled(second.desk) { if case .paused = $0 { true } else { false } })
                if case .paused(let kept) = second.desk.state { #expect(kept.done == stopped.done && kept.fraction > 0.4) }
                second.desk.resume()
                #expect(await settled(second.desk) { $0.isReady })
                let third = first.again()
                third.desk.open()
                #expect(await settled(third.desk) { $0.isReady })
                ImageGenStore.remember(helper: nil)
            }

            @Test func aFileThatIsNotWhatWasPublishedIsThrownAway() async throws {
                let rig = Self.rig(damaged: true)
                defer { try? FileManager.default.removeItem(at: rig.root) }
                rig.desk.setUp(lends: false)
                #expect(await settled(rig.desk) { $0 == .failed(.damaged) })
                #expect(!rig.files.contains { $0.contains("model.gguf") } && YourModelStore.current() == nil)
            }

            @Test func anEngineThatDoesNotRunHereIsFoundBeforeTheLargeFileIsAskedFor() async {
                let rig = Self.rig(FakeHands(runs: false))
                defer { try? FileManager.default.removeItem(at: rig.root) }
                rig.desk.setUp(lends: false)
                #expect(await settled(rig.desk) { if case .failed(.engine(let why)) = $0 { why.contains("GLIBC") } else { false } })
                #expect(!rig.files.contains { $0.contains("model.gguf") })
            }

            @Test func withoutServicesItRunsAsAPartOfTheApp() async throws {
                let rig = Self.rig(FakeHands(services: false))
                defer { try? FileManager.default.removeItem(at: rig.root) }
                rig.desk.setUp(lends: true)
                #expect(await settled(rig.desk) { $0.isReady })
                #expect(rig.desk.state == .ready(OwnModelReady(graphics: nil, lends: nil, bytes: 4_000)))
                #expect(rig.hands.said.contains { $0.hasPrefix("hold ") } && !rig.hands.said.contains { $0.contains("systemctl") })
                ImageGenStore.remember(helper: nil)
            }

            @Test func aModelNobodyAsksGoesUnlessItIsLent() async throws {
                for lends in [false, true] {
                    let rig = Self.rig()
                    defer { try? FileManager.default.removeItem(at: rig.root) }
                    rig.desk.setUp(lends: lends)
                    #expect(await settled(rig.desk) { $0.isReady })
                    rig.desk.prune(now: Date().addingTimeInterval(OwnModelDesk.keep - 60))
                    #expect(rig.desk.state.isReady)
                    rig.desk.prune(now: Date().addingTimeInterval(OwnModelDesk.keep + 86_400))
                    #expect(await settled(rig.desk) { lends ? $0.isReady : $0 == .absent })
                    ImageGenStore.remember(helper: nil)
                }
            }

            @Test func itWaitsWhileAGameRunsAndOnALowBattery() throws {
                let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: root) }
                func put(_ text: String, _ path: String) throws {
                    let file = root.appendingPathComponent(path)
                    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try text.write(to: file, atomically: true, encoding: .utf8)
                }
                func read() -> OwnModelLeave.Reading {
                    OwnModelLeave.read(
                        processes: root.appendingPathComponent("proc").path, power: root.appendingPathComponent("power").path,
                        profile: root.appendingPathComponent("profile").path)
                }
                try put("steam\n", "proc/10/comm")
                try put("Mains\n", "power/AC/type")
                try put("Battery\n", "power/BAT0/type")
                try put("Discharging\n", "power/BAT0/status")
                try put("80\n", "power/BAT0/capacity")
                try put("balanced\n", "profile")
                #expect(read() == OwnModelLeave.Reading(battery: 80) && OwnModelLeave.mayWork(read()))
                try put("20\n", "power/BAT0/capacity")
                #expect(!OwnModelLeave.mayWork(read()))
                try put("Charging\n", "power/BAT0/status")
                #expect(OwnModelLeave.mayWork(read()))
                try put("low-power\n", "profile")
                #expect(!OwnModelLeave.mayWork(read()))
                try put("performance\n", "profile")
                try put("reaper\n", "proc/20/comm")
                try put("reaper\0SteamLaunch\0AppId=570\0--\0dota2", "proc/20/cmdline")
                #expect(read().isPlaying && !OwnModelLeave.mayWork(read()))
            }

            @Test func aPhoneFindsItByItsNameOnAnyMachine() throws {
                let listing = Data(#"{"object":"list","data":[{"id":"tailscode","object":"model","owned_by":"llamacpp","meta":{"n_params":1881825088}}]}"#.utf8)
                let server = try #require(
                    YourModelSurvey.read(listing: listing, address: "http://arch:8465", machine: "arch", software: "llama.cpp"))
                let found = try #require(server.models.first)
                #expect(server.heading == "arch · Tailscode" && found.label == OwnModel.name && found.running == true)
                #expect(YourModelPick.asksOnItsOwn(found) && OwnModel.isOwn(found.helper(chosenByHand: false)))
                #expect(YourModelSurvey.ports.contains(OwnModel.port))
            }
        }
    }
#endif
