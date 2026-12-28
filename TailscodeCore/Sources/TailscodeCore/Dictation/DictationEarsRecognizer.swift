import Foundation

/// The ears a take uses when a server is chosen: the engine on this device hears the take and puts
/// its words on screen while the person speaks, and when the take ends the same audio is asked of
/// the server once, which is where the better model pays. A server that is slow, unreachable or
/// wrong changes nothing: the words already on screen stay, and the take ends at the same moment.
///
/// This is one `DictationRecognizer` around another, so every client's take, hint, undo and shaper
/// keep working without knowing a server exists.
public actor DictationEarsRecognizer: DictationRecognizer {
    /// How long the server has to answer once the person stops. The take's own settle wait is 1.2 s,
    /// and the engine's last pass shares it.
    public static let remoteBudget: TimeInterval = 0.8
    /// How long the engine on this device has to say its last words before the server is asked. Its
    /// final is already on screen in the ordinary case; this only bounds a stalled engine.
    public static let liveBudget: TimeInterval = 0.6
    /// Takes longer than this are not uploaded: a two-minute WAV is 5.8 MB, and a person dictating
    /// for longer is not in the composer's rhythm anyway.
    public static let longestTake: TimeInterval = 120

    private let live: any DictationRecognizer
    private let remote: (any DictationRemoteSettling)?
    private let budget: TimeInterval

    private var output: AsyncThrowingStream<DictationHeard, Error>.Continuation?
    private var liveTask: Task<Void, Never>?
    private var settleTask: Task<String?, Never>?
    private var pcm = Data()
    private var overflowed = false
    private var local = ""
    private var liveDone = true
    private var liveWaiters: [CheckedContinuation<Void, Never>] = []
    private var closing = false
    private var aborted = false
    private var revised = false
    private var take = 0
    private var vocabulary: [String] = []
    private var language = ""

    public init(
        live: any DictationRecognizer, remote: (any DictationRemoteSettling)?,
        budget: TimeInterval = DictationEarsRecognizer.remoteBudget
    ) {
        self.live = live
        self.remote = remote
        self.budget = budget
    }

    public func language(for choice: String?, hint: String?) async -> String? {
        await live.language(for: choice, hint: hint)
    }

    public func readiness(language: String) async -> DictationReadiness {
        await live.readiness(language: language)
    }

    public nonisolated func prepare(language: String) -> AsyncThrowingStream<Double?, Error> {
        live.prepare(language: language)
    }

    public func languages() async -> [String] {
        await live.languages()
    }

    public func lastWordsAllowance() async -> TimeInterval {
        await live.lastWordsAllowance()
    }

    public func begin(
        language: String, vocabulary: [String]
    ) async throws -> AsyncThrowingStream<DictationHeard, Error> {
        take += 1
        let token = take
        pcm.removeAll(keepingCapacity: true)
        overflowed = false
        local = ""
        liveDone = false
        closing = false
        aborted = false
        revised = false
        self.vocabulary = vocabulary
        self.language = language
        let heard = try await live.begin(language: language, vocabulary: vocabulary)
        let (stream, continuation) = AsyncThrowingStream<DictationHeard, Error>.makeStream(
            bufferingPolicy: .unbounded)
        output = continuation
        if let remote { Task { await remote.wake() } }
        liveTask = Task { [weak self] in
            do {
                for try await one in heard { await self?.forward(one, token: token) }
                await self?.liveEnded(nil, token: token)
            } catch {
                await self?.liveEnded(error, token: token)
            }
        }
        return stream
    }

    public func accept(_ data: Data) async {
        await live.accept(data)
        guard !overflowed else { return }
        let limit = Int(Self.longestTake * 24_000) * 2
        guard pcm.count + data.count <= limit else {
            overflowed = true
            pcm.removeAll(keepingCapacity: false)
            return
        }
        pcm.append(data)
    }

    public func end() async {
        guard !closing else { return }
        closing = true
        await live.end()
        await waitForLive()
        guard !aborted else { return }
        guard let remote, !overflowed, pcm.count >= 8_000 else { return finish() }
        let wav = DictationWAV.pcm16(pcm)
        let words = vocabulary
        let spoken = language
        let race = Task<String?, Never> { [budget] in
            await withTaskGroup(of: String?.self) { group in
                group.addTask {
                    try? await remote.settle(wav: wav, vocabulary: words, language: spoken)
                }
                group.addTask {
                    try? await Task.sleep(for: .seconds(budget))
                    return nil
                }
                let first = await group.next() ?? nil
                group.cancelAll()
                return first
            }
        }
        settleTask = race
        let text = await race.value
        settleTask = nil
        if let text, !text.isEmpty, text != local {
            revised = true
            output?.yield(.revision(text))
        }
        finish()
    }

    public func abort() async {
        closing = true
        aborted = true
        settleTask?.cancel()
        liveTask?.cancel()
        await live.abort()
        finish()
    }

    private func forward(_ heard: DictationHeard, token: Int) {
        guard token == take else { return }
        if case .final(let text) = heard {
            guard !revised else { return }
            local = DictationText.join(local, text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        output?.yield(heard)
    }

    private func liveEnded(_ error: Error?, token: Int) async {
        guard token == take else { return }
        liveDone = true
        let waiters = liveWaiters
        liveWaiters = []
        for waiter in waiters { waiter.resume() }
        guard let error, !closing else { return }
        output?.finish(throwing: error)
        output = nil
    }

    private func waitForLive() async {
        guard !liveDone else { return }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(Self.liveBudget)
        let timeout = Task { [weak self] in
            try? await clock.sleep(until: deadline)
            await self?.liveTimedOut()
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            if liveDone {
                continuation.resume()
            } else {
                liveWaiters.append(continuation)
            }
        }
        timeout.cancel()
    }

    private func liveTimedOut() {
        let waiters = liveWaiters
        liveWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    private func finish() {
        output?.finish()
        output = nil
    }
}

public extension DictationEars {
    /// The recognizer a take should use: the engine itself when this device is chosen, and the
    /// two-pass ears when a server is. Read at the start of every take, so a change in Settings
    /// applies to the next one without restarting anything.
    static func around(_ live: any DictationRecognizer) -> any DictationRecognizer {
        guard let server = DictationPreferences.server else { return live }
        return DictationEarsRecognizer(live: live, remote: DictationServerClient(server: server))
    }
}
