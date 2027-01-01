import CodingAgentKit
import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Setting up the person's own model from the place it is missing, in as few presses as it takes:
/// the setup looks on every machine at once, chooses the model the person already keeps warm,
/// shows what that model writes for a real turn, and files it with what it should do. Every choice
/// is made for the person and every one can be changed: another model from the list, the uses it
/// is put to, or an address typed by hand. Where nothing answers, an agent can set one up, and an
/// Ollama that holds nothing can fetch the model the setup recommends.
///
/// Not tied to any thread: each change is handed to `onChange` from whatever thread made it, and a
/// client hops to its own.
public final class YourModelSetup: @unchecked Sendable {
    public enum Page: Sendable, Equatable {
        /// Looking on the named machines.
        case looking
        /// Something usable answered: the recommendation, with the rest a press away.
        case pick
        /// Nothing usable answered.
        case getOne
        /// An address typed by hand, and what its server lists.
        case manual
        /// The chosen model writing a turn in short, and what it will be used for.
        case trying
        /// Filed.
        case done
    }

    /// Asking a server typed by hand what it lists.
    public enum Check: Sendable, Equatable {
        case idle
        case checking
        case listed([YourModelCandidate])
        case refused(String)
    }

    /// The chosen model telling the sample turn.
    public enum Trial: Sendable, Equatable {
        case idle
        case asking
        case told(NeuralGist, seconds: TimeInterval)
        case failed(String)
    }

    /// Fetching a model into an Ollama that holds none worth using.
    public enum Fetch: Sendable, Equatable {
        case idle
        case fetching(fraction: Double?, status: String)
        case failed(String)
    }

    /// What the model is filed for, each on unless the person turns it off.
    public struct Uses: Sendable, Equatable {
        public var inShort: Bool
        public var studio: Bool
        public var shipped: Bool
        public var clean: Bool

        public init(inShort: Bool = true, studio: Bool = true, shipped: Bool = true, clean: Bool = true) {
            self.inShort = inShort
            self.studio = studio
            self.shipped = shipped
            self.clean = clean
        }
    }

    public struct State: Sendable, Equatable {
        public var page: Page = .looking
        public var machines: [String] = []
        public var servers: [YourModelServer] = []
        /// Every model worth using, best first.
        public var ranked: [YourModelCandidate] = []
        public var chosen: YourModelCandidate?
        /// The person opened the whole list rather than taking the recommendation.
        public var showsAll = false
        /// Ollama servers that answered, by address, whether or not they hold a model.
        public var ollamas: [String] = []
        public var fetch: Fetch = .idle
        public var address = ""
        public var model = ""
        public var check: Check = .idle
        public var trial: Trial = .idle
        public var uses = Uses()
        /// The page the manual page goes back to.
        public var cameFrom: Page = .pick

        public var recommended: YourModelCandidate? { ranked.first }

        /// The chosen model is the one the setup chose rather than one the person picked.
        public var tookDefault: Bool { chosen != nil && chosen == ranked.first }

        /// An Ollama the setup can fetch the recommended model into, when the best model found is
        /// none or too small to tell a turn well.
        public var fetchesInto: String? {
            guard let ollama = ollamas.first else { return nil }
            if let best = ranked.first, !YourModelSetup.tooSmall(best) { return nil }
            return ollama
        }
    }

    public var onChange: (@Sendable (State) -> Void)?

    private let lock = NSLock()
    private var held = State()
    private var generation = 0
    private var trialTask: Task<Void, Never>?
    private var fetchTask: Task<Void, Never>?
    private let session: URLSession
    private let transport: any NeuralGistTransport
    private let clock: @Sendable () -> Date

    public init(
        session: URLSession = .shared, transport: any NeuralGistTransport = NeuralGistURLTransport(),
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.session = session
        self.transport = transport
        self.clock = clock
    }

    deinit {
        trialTask?.cancel()
        fetchTask?.cancel()
    }

    public var state: State { lock.withLock { held } }

    private func change(_ body: (inout State) -> Void) {
        let next = lock.withLock { () -> State in
            body(&held)
            return held
        }
        onChange?(next)
    }

    /// Looks on every place at once and lands on the recommendation, or on Get one.
    public func look(_ places: [YourModelSurvey.Place]) {
        let mine = lock.withLock { () -> Int in
            generation += 1
            return generation
        }
        change {
            $0.page = .looking
            $0.machines = []
            $0.fetch = .idle
        }
        Task { [weak self, session] in
            let places = await YourModelSurvey.distinct(places)
            guard let self, self.lock.withLock({ self.generation }) == mine else { return }
            self.change { $0.machines = places.map(\.machine) }
            let servers = await YourModelSurvey.survey(places, session: session, keepsEmptyOllama: true)
            self.landed(servers, generation: mine)
        }
    }

    /// What a survey found, as the setup reads it. Tailscode's own model on this device is left out: the page
    /// this opens from sets that one up by itself, and whoever comes here is after another. Public so a check
    /// can land a survey it made up.
    public func landed(_ found: [YourModelServer], generation mine: Int? = nil) {
        guard mine == nil || mine == lock.withLock({ generation }) else { return }
        let servers = found.filter { !$0.models.contains { OwnModel.isHere($0.helper(chosenByHand: false)) } }
        let ranked = YourModelPick.ranked(servers)
        let ollamas = servers.filter { $0.software == PlainModelScout.Kind.ollama.title }.map(\.address)
        change {
            $0.servers = servers.filter { !$0.models.isEmpty }
            $0.ranked = ranked
            $0.ollamas = ollamas
            $0.chosen = ranked.first
            $0.showsAll = false
            $0.page = ranked.isEmpty ? .getOne : .pick
        }
    }

    public func choose(_ candidate: YourModelCandidate) {
        change {
            $0.chosen = candidate
            $0.showsAll = false
        }
    }

    public func showAll(_ on: Bool) {
        change { $0.showsAll = on }
    }

    /// Takes the chosen model and has it tell the sample turn. Pressing is consent to load it.
    public func useChosen() {
        guard state.chosen != nil else { return }
        change {
            $0.page = .trying
            $0.trial = .idle
        }
        tryAgain()
    }

    public func tryAgain() {
        guard let chosen = state.chosen else { return }
        trialTask?.cancel()
        change { $0.trial = .asking }
        let helper = chosen.helper(chosenByHand: true)
        let started = clock()
        trialTask = Task { [weak self, transport, clock] in
            let gist = await NeuralGistSample.write(helper: helper, transport: transport)
            guard !Task.isCancelled else { return }
            let took = clock().timeIntervalSince(started)
            self?.change {
                guard $0.chosen == chosen else { return }
                $0.trial = gist.map { .told($0, seconds: took) } ?? .failed(NeuralGistSample.failed)
            }
        }
    }

    public func setUses(_ uses: Uses) {
        change { $0.uses = uses }
    }

    /// Back one page: from the sample to the list, from a typed address to where it came from.
    public func back() {
        trialTask?.cancel()
        change { state in
            switch state.page {
            case .trying:
                state.trial = .idle
                let found = state.chosen.map { chosen in state.ranked.contains(chosen) } ?? false
                if found {
                    state.page = .pick
                } else if state.check != .idle {
                    state.page = .manual
                } else {
                    state.page = state.ranked.isEmpty ? .getOne : .pick
                }
            case .manual:
                state.page = state.cameFrom
            default:
                break
            }
        }
    }

    /// Files the chosen model with its uses. The model the setup chose is filed as found, so a
    /// better one kept warm later can take its place; one the person picked is kept. On a device with a
    /// model of its own whoever goes through with this wants another to write, which is a pick.
    @discardableResult
    public func finish() -> ImageGenHelper? {
        let now = state
        guard let chosen = now.chosen else { return nil }
        YourModelStore.choose(chosen, byHand: !now.tookDefault || NeuralGistDesk.shared.deviceModel != nil)
        YourModelStore.setStudio(now.uses.studio)
        NeuralGistSetting.set(now.uses.inShort)
        ShippedSetting.set(now.uses.shipped)
        CleanSetting.update { $0.modelTidies = now.uses.clean }
        NeuralGistInvite.settle()
        NeuralGistDesk.shared.settingsChanged()
        change { $0.page = .done }
        return YourModelStore.current()
    }

    public func openManual() {
        change {
            if $0.page != .manual { $0.cameFrom = $0.page == .trying ? .pick : $0.page }
            $0.page = .manual
            if $0.address.isEmpty, let chosen = $0.chosen ?? $0.ranked.first {
                $0.address = chosen.address
                $0.model = chosen.model
            }
        }
    }

    public func setAddress(_ address: String) {
        change {
            guard $0.address != address else { return }
            $0.address = address
            $0.check = .idle
        }
    }

    public func setModel(_ model: String) {
        change { $0.model = model }
    }

    /// Asks the typed server what it lists. Only an address on this device or the person's own
    /// network is asked, since nothing a telling reads may leave it.
    public func check() {
        let typed = state.address
        guard let base = Self.base(typed) else {
            change { $0.check = .refused(YourModelSetupWords.notPrivate) }
            return
        }
        change { $0.check = .checking }
        Task { [weak self, session] in
            let found = await YourModelSurvey.server(at: base, session: session)
            self?.change { state in
                guard state.address == typed else { return }
                guard let found, !found.models.isEmpty else {
                    state.check = .refused(YourModelSetupWords.nothingListed)
                    return
                }
                let ranked = YourModelPick.ranked([found])
                let listed = ranked.isEmpty ? found.models : ranked
                state.check = .listed(listed)
                let typedModel = state.model
                if !listed.contains(where: { $0.model == typedModel }) {
                    state.model = listed.first?.model ?? ""
                }
            }
        }
    }

    /// Takes what was typed: the model the server listed under that name, or the typed name at the
    /// typed address where the server was not asked.
    public func useTyped() {
        let now = state
        guard let base = Self.base(now.address) else {
            change { $0.check = .refused(YourModelSetupWords.notPrivate) }
            return
        }
        let name = now.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            check()
            return
        }
        var candidate = YourModelCandidate(
            address: base, model: name, machine: YourModelSurvey.machineName(URL(string: base)?.host ?? base))
        if case .listed(let listed) = now.check, let match = listed.first(where: { $0.model == name }) {
            candidate = match
        }
        change { $0.chosen = candidate }
        useChosen()
    }

    /// A typed address as the base a server is asked at: a scheme added where none was typed, the
    /// `/v1` an OpenAI-shaped address carries taken off, and nil for anything off the person's
    /// own network.
    public static func base(_ typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard let url = PlainModel.endpoint(text) else { return nil }
        var base = url.absoluteString
        for tail in ["/chat/completions", "/v1"] where base.hasSuffix(tail) { base.removeLast(tail.count) }
        while base.hasSuffix("/") { base.removeLast() }
        guard var parts = URLComponents(string: base) else { return nil }
        if parts.port == nil, parts.scheme == "http", parts.path.isEmpty { parts.port = 11434 }
        return parts.string
    }

    /// Has an Ollama fetch the recommended model, then looks at it again and chooses it.
    public func fetchRecommended() {
        guard let address = state.fetchesInto else { return }
        fetchTask?.cancel()
        change { $0.fetch = .fetching(fraction: nil, status: YourModelSetupWords.fetchStarting) }
        let name = YourModelSetup.recommendedOllama
        let report: OllamaPull.Progress = { [weak self] fraction, status in
            self?.change { $0.fetch = .fetching(fraction: fraction, status: status) }
        }
        fetchTask = Task { [weak self, session] in
            do {
                try await OllamaPull.pull(
                    name, at: address, session: session, expectedBytes: YourModelSetup.recommendedBytes, progress: report)
                guard !Task.isCancelled else { return }
                let server = await YourModelSurvey.server(at: address, session: session)
                self?.fetched(server, name: name)
            } catch {
                guard !Task.isCancelled else { return }
                let reason = (error as? OllamaPull.Failure)?.reason ?? YourModelSetupWords.fetchFailed
                self?.change { $0.fetch = .failed(reason) }
            }
        }
    }

    public func cancelFetch() {
        fetchTask?.cancel()
        change { $0.fetch = .idle }
    }

    private func fetched(_ server: YourModelServer?, name: String) {
        change { state in
            state.fetch = .idle
            guard let server else { return }
            state.servers.removeAll { $0.address == server.address }
            state.servers.insert(server, at: 0)
            state.ranked = YourModelPick.ranked(state.servers)
            let pulled = server.models.first { $0.model == name || $0.model.hasPrefix(name + ":") || name.hasPrefix($0.model) }
            state.chosen = pulled ?? state.ranked.first
            state.page = state.chosen == nil ? .getOne : .pick
        }
    }

    /// The model fetched into an Ollama that has nothing worth using. Ollama's copy of the one half its size is
    /// only a fifth smaller, so there is no reason to take less.
    public static let recommendedOllama = "qwen3.5:4b"
    public static let recommendedLabel = "Qwen3.5 4B"
    public static let recommendedSize = "3.3 GB"
    static let recommendedBytes = 3_324_173_934.0

    /// Given a turn in parts to name (`SmallModel`), a model of 1.9 billion parameters told all of forty long
    /// real turns, 39 of them without a slip. One of 0.8 billion slipped in twelve, which reads worse than the
    /// outline.
    public static let smallestThatTells = 1.7

    /// A model known to be too small to tell a turn well. A model whose size is unknown is not.
    public static func tooSmall(_ candidate: YourModelCandidate) -> Bool {
        guard let size = candidate.parameters else { return false }
        return size < smallestThatTells
    }
}

/// The offer Ironwit makes where a turn is outlined because no model is the person's: set one up,
/// or not now, which is remembered so the offer is never made again.
public enum NeuralGistInvite {
    public static let key = "tailscode.image.gistInvite"

    /// Whether an outline offers the setup: nothing is filed, the device has no model of its own to
    /// tell the turn, the person has not turned telling off and has not said not now, and the desk
    /// is not muted for a check.
    public static func shows(for pane: NeuralGistPane?) -> Bool {
        guard let pane, !pane.isModelWritten, !pane.isWriting else { return false }
        return isOpen
    }

    /// A check's answer in place of the device's, so a selftest that mutes the desk can still
    /// see the offer drawn and taken away.
    nonisolated(unsafe) public static var openOverride: Bool?

    public static var isOpen: Bool {
        if let openOverride { return openOverride }
        guard UserDefaults.standard.string(forKey: key) == nil, NeuralGistSetting.isOn,
            !NeuralGistDesk.shared.isMuted
        else { return false }
        return YourModelStore.current() == nil && NeuralGistDesk.shared.deviceModel == nil
    }

    public static func decline() {
        UserDefaults.standard.set("declined", forKey: key)
        StoreNotice.post(NeuralGistDesk.didChange)
    }

    /// A model was filed through the setup: the offer has done its work.
    static func settle() {
        UserDefaults.standard.set("set", forKey: key)
    }

    /// For a check: the offer as if never answered.
    public static func reset() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// Fetching a model into Ollama through its own pull route, reading the progress lines it streams
/// as they arrive. A delegate rather than `URLSession.bytes`, which every Foundation has.
public final class OllamaPull: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    public enum Failure: Error, Sendable, Equatable {
        case refused(String)
        case unreachable

        public var reason: String {
            switch self {
            case .refused(let message): return message
            case .unreachable: return YourModelSetupWords.fetchUnreachable
            }
        }
    }

    public typealias Progress = @Sendable (Double?, String) -> Void

    private let lock = NSLock()
    private let progress: Progress
    private let expected: Double
    private var layers: [String: (total: Double, done: Double)] = [:]
    private var continuation: CheckedContinuation<Void, Error>?
    private var pending = Data()
    private var failure: Failure?
    private var succeeded = false
    private var status: Int?

    private init(progress: @escaping Progress, expected: Double) {
        self.progress = progress
        self.expected = expected
    }

    /// `expectedBytes` is what the whole model weighs, where it is known: Ollama reports one layer
    /// at a time, so without it the bar would fill for the projector and start again for the model.
    public static func pull(
        _ model: String, at address: String, session base: URLSession = .shared, expectedBytes: Double = 0,
        progress: @escaping Progress
    ) async throws {
        guard let url = URL(string: address + "/api/pull") else { throw Failure.unreachable }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 3600
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["model": model, "stream": true])
        let reader = OllamaPull(progress: progress, expected: expectedBytes)
        let session = URLSession(configuration: base.configuration, delegate: reader, delegateQueue: nil)
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                reader.lock.withLock { reader.continuation = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
        session.finishTasksAndInvalidate()
    }

    public func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        lock.withLock { status = (response as? HTTPURLResponse)?.statusCode }
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var lines: [Data] = []
        lock.withLock {
            pending.append(data)
            while let newline = pending.firstIndex(of: 0x0A) {
                lines.append(Data(pending[pending.startIndex..<newline]))
                pending.removeSubrange(pending.startIndex...newline)
            }
        }
        for line in lines { read(line) }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let rest = lock.withLock { () -> Data in
            defer { pending = Data() }
            return pending
        }
        if !rest.isEmpty { read(rest) }
        let outcome = lock.withLock { () -> (CheckedContinuation<Void, Error>?, Result<Void, Error>) in
            let continuation = self.continuation
            self.continuation = nil
            if error != nil { return (continuation, .failure(Failure.unreachable)) }
            if let failure { return (continuation, .failure(failure)) }
            if status != 200 { return (continuation, .failure(Failure.refused(YourModelSetupWords.fetchFailed))) }
            return (continuation, succeeded ? .success(()) : .failure(Failure.refused(YourModelSetupWords.fetchFailed)))
        }
        outcome.0?.resume(with: outcome.1)
    }

    /// One progress line: `{"status": "pulling 6a0746a1ec1a", "total": 2019377376, "completed": 1348}`,
    /// `{"status": "success"}`, or `{"error": "…"}`.
    private func read(_ line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        if let message = object["error"] as? String {
            lock.withLock { failure = .refused(message) }
            return
        }
        guard let status = object["status"] as? String else { return }
        if status == "success" {
            lock.withLock { succeeded = true }
            progress(1, YourModelSetupWords.fetchDone)
            return
        }
        let layerTotal = (object["total"] as? NSNumber)?.doubleValue ?? 0
        let layerDone = (object["completed"] as? NSNumber)?.doubleValue ?? 0
        let digest = (object["digest"] as? String) ?? status
        let (total, done) = lock.withLock { () -> (Double, Double) in
            if layerTotal > 0 { layers[digest] = (layerTotal, layerDone) }
            let seen = layers.values.reduce((0.0, 0.0)) { ($0.0 + $1.total, $0.1 + $1.done) }
            return (max(seen.0, expected), seen.1)
        }
        let fraction = total > 0 && layerTotal > 0 ? min(max(done / total, 0), 1) : nil
        progress(fraction, Self.said(status, total: layerTotal > 0 ? total : 0, done: done))
    }

    /// Ollama's own status in a person's words: a layer's digest never shown.
    static func said(_ status: String, total: Double, done: Double) -> String {
        if status.hasPrefix("pulling"), total > 0 {
            return YourModelSetupWords.fetchProgress(done: done, total: total)
        }
        if status.hasPrefix("pulling manifest") { return YourModelSetupWords.fetchStarting }
        if status.hasPrefix("verifying") { return YourModelSetupWords.fetchVerifying }
        if status.hasPrefix("writing") { return YourModelSetupWords.fetchVerifying }
        return YourModelSetupWords.fetchStarting
    }
}
