#if os(Linux)
    import CodingAgentKit
    import Foundation
    import Glibc

    #if canImport(FoundationNetworking)
        import FoundationNetworking
    #endif

    /// Sets Tailscode's own model up on this computer, keeps it running and takes it away again, each with one press.
    ///
    /// What it puts on the disk is in one folder: the engine, the model, and a record of what was set up. Every
    /// file is checked against what was published before it is opened, and moved into place whole, so a file that
    /// is there is a file that is good. A download goes on where it was after a pause, a lost network or a restart.
    /// The engine runs as a service of the person's own session where there is one, so the phone can still ask it
    /// with the app closed, and otherwise as a part of the app (a Flatpak has no way to a service).
    ///
    /// Nothing here is on a main thread. Every change is told to whoever watches, from whatever thread made it.
    public final class OwnModelDesk: OwnModelKeeping, @unchecked Sendable {
        public static let shared = OwnModelDesk(
            folder: TailscodeFolder.support.appendingPathComponent("Own model", isDirectory: true),
            units: configuration.appendingPathComponent("systemd/user", isDirectory: true))

        private static var configuration: URL {
            let named = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            return named.map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config", isDirectory: true)
        }

        /// A model nobody has asked for this long goes, unless other devices borrow it, whose asks are not seen here.
        static let keep: TimeInterval = 120 * 86_400
        static let pruneInterval: TimeInterval = 86_400

        /// What is set up, as the next launch reads it.
        private struct Record: Codable, Equatable {
            var version: String
            var engine: String
            var model: String
            var graphics: OwnModelGraphics?
            var lends: Bool
        }

        /// A setup the person started and has not finished.
        private struct Wish: Codable {
            var lends: Bool
            var isPaused: Bool
        }

        private let folder: URL
        private let units: URL
        private let fetcher: any OwnModelFetching
        private let hands: any OwnModelHands
        private let release: OwnModelRelease?
        private let host: @Sendable () -> OwnModelHost
        private let lock = NSLock()
        private var held = OwnModelState.unknown
        private var job: Task<Void, Never>?
        private var generation = 0
        private var watchers: [UUID: @Sendable (OwnModelState) -> Void] = [:]
        private var pruner: DispatchSourceTimer?
        /// The session has a place for services and would not run one.
        private var isRefused = false

        init(
            folder: URL, units: URL, fetcher: any OwnModelFetching = OwnModelFetcher(),
            hands: any OwnModelHands = OwnModelSystem(), release: OwnModelRelease? = OwnModelRelease.current(for: machine),
            host: (@Sendable () -> OwnModelHost)? = nil
        ) {
            self.folder = folder
            self.units = units
            self.fetcher = fetcher
            self.hands = hands
            self.release = release
            self.host = host ?? { Self.reading(folder) }
        }

        deinit { pruner?.cancel() }

        public var state: OwnModelState { lock.withLock { held } }

        @discardableResult
        public func watch(_ handler: @escaping @Sendable (OwnModelState) -> Void) -> UUID {
            let id = UUID()
            lock.withLock { watchers[id] = handler }
            return id
        }

        public func unwatch(_ id: UUID) { _ = lock.withLock { watchers.removeValue(forKey: id) } }

        /// How much there is to fetch, for the offer.
        public var size: Int64 { release?.bytes ?? 0 }

        /// Whether this computer can hand the model to the person's other devices: it is on their tailnet and has the
        /// system's own way to do it.
        public var canLend: Bool { tailnetAddress != nil && hands.proxy != nil && hasServices }

        private var hasServices: Bool { hands.hasServices && !lock.withLock { isRefused } }

        private var tailnetAddress: String? {
            hands.addresses.filter { PairingLink.isTailnetAddress($0) && !$0.contains(":") }.sorted().first
        }

        /// Reads where things stand, at a launch: starts a model that is set up and not running, and goes on with a
        /// download the last launch did not finish. Called once; the daily look for what has lapsed starts here.
        public func open() {
            lock.withLock {
                guard pruner == nil else { return }
                let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
                timer.schedule(deadline: .now() + 90, repeating: Self.pruneInterval, leeway: .seconds(600))
                timer.setEventHandler { [weak self] in self?.prune() }
                timer.resume()
                pruner = timer
            }
            work { desk in
                if let record = desk.record {
                    try await desk.start(record, files: false)
                } else if let wish = desk.wish {
                    guard !wish.isPaused else { return desk.say(.paused(desk.arrived())) }
                    try await desk.fetchAndStart(lends: wish.lends)
                } else {
                    desk.say(desk.standing())
                }
            }
        }

        /// Fetches what is missing, starts it and files it as the person's model. Safe to press again at any point:
        /// it goes on from what is there.
        public func setUp(lends: Bool) {
            if state.isReady { return file() }
            wish = Wish(lends: lends, isPaused: false)
            work { desk in
                try await desk.fetchAndStart(lends: lends)
            }
        }

        /// Stops the download and keeps what has arrived.
        public func pause() {
            guard case .fetching(let download) = state else { return }
            stop()
            wish?.isPaused = true
            say(.paused(OwnModelDownload(done: download.done, total: download.total, perSecond: 0)))
        }

        public func resume() {
            guard let wish else { return }
            setUp(lends: wish.lends)
        }

        /// Takes everything it put on this computer away: the service, the engine, the model, and its place as the
        /// person's model.
        public func remove() {
            stop()
            if OwnModel.isOwn(YourModelStore.current()), YourModelStore.current().map(OwnModel.isHere) == true {
                ImageGenStore.remember(helper: nil)
            }
            work { desk in
                await desk.takeDown()
                try? FileManager.default.removeItem(at: desk.folder)
                desk.say(desk.standing())
            }
        }

        /// Whether the person's other devices may ask it.
        public func setLends(_ on: Bool) {
            guard var record, case .ready(var ready) = state, ready.lends != nil else { return }
            record.lends = on
            self.record = record
            ready.lends = on
            say(.ready(ready))
            let changed = record
            Task.detached(priority: .utility) { [self] in await lend(changed) }
        }

        /// The model was just asked, so it is not the one to go.
        func used() {
            guard let record else { return }
            CacheDiet.used(folder.appendingPathComponent(record.model))
        }

        /// How much of a turn's log it is given: on a processor alone reading is what takes the time, so it reads a
        /// shorter one and tells the turn in two goes where that is not enough.
        var logBudget: Int {
            if case .ready(let ready) = state, ready.graphics == nil { return 6_000 }
            return NeuralGistAsk.logBudget
        }

        /// One piece of work at a time, the newest. Work that was replaced says nothing more.
        private func work(_ body: @escaping @Sendable (OwnModelDesk) async throws -> Void) {
            stop()
            lock.withLock {
                let mine = generation
                job = Task.detached(priority: .utility) { [weak self] in
                    guard let self else { return }
                    do { try await body(self) } catch is CancellationError {} catch {
                        guard lock.withLock({ generation == mine }) else { return }
                        say(.failed(error as? OwnModelFailure ?? .engine(error.localizedDescription)))
                    }
                }
            }
        }

        private func stop() {
            let running = lock.withLock { () -> Task<Void, Never>? in
                generation += 1
                defer { job = nil }
                return job
            }
            running?.cancel()
        }

        private func say(_ state: OwnModelState) {
            guard !Task.isCancelled else { return }
            let told = lock.withLock { () -> [@Sendable (OwnModelState) -> Void] in
                guard held != state else { return [] }
                held = state
                return Array(watchers.values)
            }
            told.forEach { $0(state) }
        }

        private func standing() -> OwnModelState {
            host().unfit(for: release).map(OwnModelState.unfit) ?? .absent
        }

        private func fetchAndStart(lends: Bool) async throws {
            guard let release else { return say(.unfit(.processor)) }
            if let unfit = host().unfit(for: release, here: arrived().done) { return say(.unfit(unfit)) }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch { throw OwnModelFailure.disk(folder.path) }
            say(.fetching(arrived()))
            let pace = Pace(done: arrived().done)
            let engine = "engine-\(release.engine.sha256.prefix(12))"
            if !FileManager.default.isExecutableFile(atPath: binary(in: engine).path) {
                let archive = try await bring(release.engine, pace: pace, before: 0)
                try await unpack(archive, as: engine)
            }
            let graphics = try await graphics(engine)
            let model = "\(release.model.sha256.prefix(12))-\(release.model.name)"
            let place = folder.appendingPathComponent(model)
            if !FileManager.default.isReadableFile(atPath: place.path) {
                let arrived = try await bring(release.model, pace: pace, before: release.engine.bytes)
                try move(arrived, to: place)
            }
            say(.preparing)
            let record = Record(
                version: release.version, engine: engine, model: model, graphics: graphics,
                lends: lends && canLend)
            try await start(record, files: true)
            self.record = record
            wish = nil
            dropOthers(than: record)
            if state.isReady { file() }
        }

        /// What a download's pace is measured from.
        private final class Pace: @unchecked Sendable {
            let began = ProcessInfo.processInfo.systemUptime
            let from: Int64

            init(done: Int64) { from = done }

            func perSecond(_ done: Int64) -> Double {
                Double(max(0, done - from)) / max(0.5, ProcessInfo.processInfo.systemUptime - began)
            }
        }

        private func part(of file: OwnModelFile) -> URL {
            folder.appendingPathComponent("\(file.sha256.prefix(12))-\(file.name).part")
        }

        private func arrived() -> OwnModelDownload {
            guard let release else { return OwnModelDownload(done: 0, total: 0, perSecond: 0) }
            let engine = FileManager.default.isExecutableFile(atPath: binary(in: "engine-\(release.engine.sha256.prefix(12))").path)
                ? release.engine.bytes : Self.size(of: part(of: release.engine))
            let model = Self.size(of: part(of: release.model))
                + Self.size(of: folder.appendingPathComponent("\(release.model.sha256.prefix(12))-\(release.model.name)"))
            return OwnModelDownload(done: min(engine + model, release.bytes), total: release.bytes, perSecond: 0)
        }

        private static func size(of file: URL) -> Int64 {
            ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.int64Value ?? 0
        }

        /// The file, whole and checked. One that does not match what was published is thrown away at once, so the next
        /// try starts clean.
        private func bring(_ file: OwnModelFile, pace: Pace, before: Int64) async throws -> URL {
            let part = part(of: file)
            let total = release?.bytes ?? 0
            try await fetcher.fetch(file, to: part) { [weak self] done in
                let sofar = before + done
                self?.say(.fetching(OwnModelDownload(done: sofar, total: total, perSecond: pace.perSecond(sofar))))
            }
            try Task.checkCancellation()
            if before > 0 { say(.preparing) }
            guard SpeechPackStore.sha256(of: part) == file.sha256 else {
                try? FileManager.default.removeItem(at: part)
                throw OwnModelFailure.damaged
            }
            return part
        }

        private func move(_ from: URL, to place: URL) throws {
            try? FileManager.default.removeItem(at: place)
            do { try FileManager.default.moveItem(at: from, to: place) } catch {
                throw OwnModelFailure.disk(error.localizedDescription)
            }
        }

        private func binary(in engine: String) -> URL { folder.appendingPathComponent("\(engine)/llama-server") }

        /// Opens the engine beside where it ends up, keeps the one program it needs of the thirty inside, and moves it
        /// into place.
        private func unpack(_ archive: URL, as engine: String) async throws {
            let opened = folder.appendingPathComponent(engine + ".open", isDirectory: true)
            try? FileManager.default.removeItem(at: opened)
            try FileManager.default.createDirectory(at: opened, withIntermediateDirectories: true)
            let done = await hands.run(
                ["tar", "-xzf", archive.path, "-C", opened.path, "--strip-components=1", "--no-same-owner"], within: 120)
            guard done.status == 0 else {
                try? FileManager.default.removeItem(at: opened)
                throw OwnModelFailure.engine(done.output)
            }
            for file in (try? FileManager.default.contentsOfDirectory(at: opened, includingPropertiesForKeys: nil)) ?? [] {
                let name = file.lastPathComponent
                guard name != "llama-server", !name.contains(".so"), !name.uppercased().hasPrefix("LICENSE") else { continue }
                try? FileManager.default.removeItem(at: file)
            }
            try move(opened, to: folder.appendingPathComponent(engine, isDirectory: true))
            try? FileManager.default.removeItem(at: archive)
        }

        /// What the engine finds to run on, which is also the proof that it runs here at all, before the large file is
        /// asked for.
        private func graphics(_ engine: String) async throws -> OwnModelGraphics? {
            let listed = await hands.run([binary(in: engine).path, "--list-devices"], within: 60)
            guard listed.status == 0 else {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(engine))
                throw OwnModelFailure.engine(String(listed.output.suffix(300)))
            }
            return OwnModelGraphics.best(of: OwnModelGraphics.read(listed.output))
        }

        /// Starts the engine and waits until the model answers as itself.
        private func start(_ record: Record, files: Bool) async throws {
            guard FileManager.default.isExecutableFile(atPath: binary(in: record.engine).path),
                FileManager.default.isReadableFile(atPath: folder.appendingPathComponent(record.model).path)
            else {
                self.record = nil
                return say(standing())
            }
            let command = [binary(in: record.engine).path] + OwnModelLaunch.arguments(
                model: folder.appendingPathComponent(record.model).path, graphics: record.graphics,
                processors: host().processors)
            let unit = OwnModelLaunch.unit(engine: command[0], arguments: Array(command.dropFirst()))
            if !files {
                let isCurrent = !hasServices || unitText(OwnModelLaunch.service) == unit
                if isCurrent, await hands.answers() {
                    if hasServices, !isLent(as: record) { await lend(record) }
                    return say(.ready(ready(record)))
                }
                say(.preparing)
            }
            if try await serve(unit) { await lend(record) } else { try hands.hold(command) }
            for _ in 0..<240 {
                try Task.checkCancellation()
                if await hands.answers() {
                    if files, record.graphics != nil { await hands.warm() }
                    return say(.ready(ready(record)))
                }
                try await Task.sleep(for: .milliseconds(250))
            }
            throw OwnModelFailure.silent
        }

        /// Starts it as a service of the person's session, which outlives the app. False where the session runs none,
        /// as inside a container: there it runs as a part of the app, and nobody borrows it.
        private func serve(_ unit: String) async throws -> Bool {
            guard hasServices else { return false }
            try write(unit, to: OwnModelLaunch.service)
            for words in [["daemon-reload"], ["restart", OwnModelLaunch.service]] {
                let said = await hands.run(["systemctl", "--user"] + words, within: 30)
                guard said.status == 0 else {
                    lock.withLock { isRefused = true }
                    try? FileManager.default.removeItem(at: units.appendingPathComponent(OwnModelLaunch.service))
                    return false
                }
            }
            return true
        }

        private func ready(_ record: Record) -> OwnModelReady {
            OwnModelReady(
                graphics: record.graphics?.name, lends: canLend ? record.lends : nil,
                bytes: Self.size(of: folder.appendingPathComponent(record.model)))
        }

        private func unitText(_ name: String) -> String? {
            try? String(contentsOf: units.appendingPathComponent(name), encoding: .utf8)
        }

        /// Whether the door on the tailnet stands as the record has it. The computer's address there can change.
        private func isLent(as record: Record) -> Bool {
            let stands = unitText(OwnModelLaunch.lending + ".socket")
            guard record.lends, let address = tailnetAddress else { return stands == nil || record.lends }
            return stands == OwnModelLaunch.lendingSocket(address: address)
        }

        /// The app is closing: an engine that runs as a part of it goes with it.
        public func close() {
            stop()
            hands.letGo()
        }

        private func file() {
            YourModelStore.choose(OwnModel.candidate(), byHand: true)
        }

        private func write(_ text: String, to name: String) throws {
            do {
                try FileManager.default.createDirectory(at: units, withIntermediateDirectories: true)
                try text.write(to: units.appendingPathComponent(name), atomically: true, encoding: .utf8)
            } catch { throw OwnModelFailure.disk(units.path) }
        }

        /// Opens or closes the door on the tailnet. A model other devices borrow starts with the session, whether or
        /// not the app is open; one only this app asks starts with the app.
        private func lend(_ record: Record) async {
            let (socket, service) = (OwnModelLaunch.lending + ".socket", OwnModelLaunch.lending + ".service")
            func system(_ words: String...) async { _ = await hands.run(["systemctl", "--user"] + words, within: 30) }
            guard record.lends, let address = tailnetAddress, let proxy = hands.proxy else {
                await system("disable", "--now", socket, service)
                await system("disable", OwnModelLaunch.service)
                for unit in [socket, service] { try? FileManager.default.removeItem(at: units.appendingPathComponent(unit)) }
                return await system("daemon-reload")
            }
            try? write(OwnModelLaunch.lendingSocket(address: address), to: socket)
            try? write(OwnModelLaunch.lendingService(proxy: proxy), to: service)
            await system("daemon-reload")
            await system("enable", OwnModelLaunch.service)
            await system("enable", socket)
            await system("restart", socket)
        }

        private func takeDown() async {
            hands.letGo()
            guard hasServices else { return }
            let all = [OwnModelLaunch.lending + ".socket", OwnModelLaunch.lending + ".service", OwnModelLaunch.service]
            _ = await hands.run(["systemctl", "--user", "disable", "--now"] + all, within: 30)
            for unit in all { try? FileManager.default.removeItem(at: units.appendingPathComponent(unit)) }
            _ = await hands.run(["systemctl", "--user", "daemon-reload"], within: 20)
        }

        private func read<T: Decodable>(_ name: String) -> T? {
            (try? Data(contentsOf: folder.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }

        private func write<T: Encodable>(_ value: T?, _ name: String) {
            let place = folder.appendingPathComponent(name)
            guard let value, let data = try? JSONEncoder().encode(value) else {
                try? FileManager.default.removeItem(at: place)
                return
            }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: place, options: .atomic)
        }

        private var record: Record? {
            get { read("installed.json") }
            set { write(newValue, "installed.json") }
        }

        private var wish: Wish? {
            get { read("setup.json") }
            set { write(newValue, "setup.json") }
        }

        /// What an older release left.
        private func dropOthers(than record: Record) {
            for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
                guard ![record.engine, record.model, "installed.json"].contains(file) else { continue }
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
            }
        }

        /// A model nobody asks goes, and so does a download nobody finished for a month.
        func prune(now: Date = Date()) {
            guard lock.withLock({ job == nil || !held.isWorking }) else { return }
            if let record {
                let last = CacheDiet.touched(folder.appendingPathComponent(record.model)) ?? now
                if !record.lends, now.timeIntervalSince(last) > Self.keep { remove() }
                return
            }
            let parts = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            guard let newest = parts.compactMap(CacheDiet.touched).max(), now.timeIntervalSince(newest) > 30 * 86_400 else { return }
            try? FileManager.default.removeItem(at: folder)
            say(standing())
        }

        private static let machine: String = {
            var name = utsname()
            guard uname(&name) == 0 else { return "" }
            return withUnsafeBytes(of: &name.machine) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
        }()

        /// "glibc 2.41", or nothing on a system with another C library.
        private static let library: String? = {
            var text = [CChar](repeating: 0, count: 64)
            guard confstr(Int32(_CS_GNU_LIBC_VERSION), &text, text.count) > 0 else { return nil }
            let said = String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            return said.split(separator: " ").last.map(String.init)
        }()

        private static func reading(_ folder: URL) -> OwnModelHost {
            var place = folder
            while !FileManager.default.fileExists(atPath: place.path), place.path != "/" { place.deleteLastPathComponent() }
            let disk = (try? FileManager.default.attributesOfFileSystem(forPath: place.path))?[.systemFreeSize] as? NSNumber
            return OwnModelHost(
                machine: machine, memory: Int64(ProcessInfo.processInfo.physicalMemory),
                freeDisk: disk?.int64Value ?? .max, library: library,
                processors: ProcessInfo.processInfo.activeProcessorCount)
        }
    }
#endif
