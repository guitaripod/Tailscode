import Foundation

/// How long a test waits for work on another thread, counted in the rests it asked for and never in
/// the time the scheduler kept it from coming back: a full run queues thousands of tests on the
/// cooperative pool, and a poll resumed thirty seconds late has spent one rest of its patience, not
/// thirty seconds of it, while the work it waits on was held back just as long. A wall-clock limit
/// many times the patience still ends a wait that can never be met.
struct Patience {
    private var restsLeft: Int
    private let rest: Duration
    private let giveUp: ContinuousClock.Instant

    init(seconds: TimeInterval, rest: Duration = .milliseconds(2)) {
        let restSeconds = Double(rest.components.attoseconds) / 1e18 + Double(rest.components.seconds)
        restsLeft = max(1, Int((seconds / restSeconds).rounded(.up)))
        self.rest = rest
        giveUp = .now + .seconds(seconds * 20)
    }

    /// Rests once, answering false when the patience is spent.
    mutating func wait() async -> Bool {
        guard restsLeft > 0, ContinuousClock.now < giveUp else { return false }
        restsLeft -= 1
        try? await Task.sleep(for: rest)
        return true
    }
}

/// Waits until `done` holds or `seconds` of wall time have passed, and answers whether it held.
/// The runner keeps every core busy with other tests, so work a test waits on can sit queued for
/// many seconds before it runs at all: a count of rests runs out first. The limit is far past
/// anything a healthy run needs, a passing wait never reaches it, and `done` is asked once more
/// after the last rest however late that rest ends.
func waitUntil(
    seconds: Double = 30, isolation: isolated (any Actor)? = #isolation, _ done: () async -> Bool
) async -> Bool {
    let giveUp = ContinuousClock.now + .seconds(seconds)
    while ContinuousClock.now < giveUp {
        if await done() { return true }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return await done()
}
