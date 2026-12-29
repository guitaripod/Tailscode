import CodingAgentKit
import Foundation

/// A level picked while the agent works reaches the turn under way: the server ends the turn's
/// step once its tools have answered and carries on at the new level (`setLiveEffort`, the
/// bridge's `POST /sessions/:id/effort`). The agent's face keeps the power the last message went
/// out at (`SentEffort`), because a message going out is what transforms it; the box's ring and
/// its pill answer the pick, so nothing else is said about it.
public enum RunningEffort {
    /// Whether a pick is one a running turn can take without a message: a level of the model's
    /// own, never the server deciding and never ultracode, which a message summons.
    public static func isSendable(_ level: String?) -> Bool {
        guard let level, let entry = EffortVocabulary.entry(level) else { return level?.isEmpty == false }
        return entry.role != .power && entry.role != .automatic
    }

    /// Carries the picks made while a turn runs to its server: one request once the hand has
    /// paused (`EffortVoice.settle`), one at a time, so a slide along the rail or a charge
    /// through five rungs is one change and the last pick is the one the turn ends up at. A
    /// pick of the level the turn already runs at sends nothing, and neither does one the turn
    /// cannot take without a message: the next message carries it.
    public final class Courier: @unchecked Sendable {
        public typealias Send = @Sendable (String) async throws -> LiveEffort
        public typealias Sleeper = @Sendable (TimeInterval) async -> Void

        private let delay: TimeInterval
        private let sleeper: Sleeper
        private let send: Send
        private let lock = NSLock()
        private var generation = 0
        private var line: Task<Void, Never>?
        private var settled: String?
        private var turns = 0

        public init(
            settle: TimeInterval = EffortVoice.settle,
            sleeper: @escaping Sleeper = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
            send: @escaping Send
        ) {
            self.delay = settle
            self.sleeper = sleeper
            self.send = send
        }

        /// A level picked while a turn runs at `turnRunsAt` (the level its message went out at,
        /// nil when unknown).
        public func note(_ level: String?, turnRunsAt: String?) {
            let mine = lock.withLock { () -> Int in
                generation += 1
                return generation
            }
            guard let level, RunningEffort.isSendable(level) else { return }
            Task.detached { [delay, sleeper, weak self] in
                await sleeper(delay)
                self?.queue(level, mine: mine, turnRunsAt: turnRunsAt)
            }
        }

        /// The turn ended: what it took in is forgotten, and a pick still settling is dropped,
        /// because the next message carries the level.
        public func turnEnded() {
            lock.withLock {
                generation += 1
                turns += 1
                settled = nil
            }
        }

        private func queue(_ level: String, mine: Int, turnRunsAt: String?) {
            lock.lock()
            defer { lock.unlock() }
            guard generation == mine else { return }
            let previous = line
            line = Task.detached { [weak self] in
                await previous?.value
                await self?.deliver(level, mine: mine, turnRunsAt: turnRunsAt)
            }
        }

        private func deliver(_ level: String, mine: Int, turnRunsAt: String?) async {
            let (current, runsAt, turn) = lock.withLock {
                (generation == mine, settled ?? turnRunsAt, turns)
            }
            guard current, !EffortVocabulary.same(runsAt, level) else { return }
            guard let applies = try? await send(level), applies == .nextStep else { return }
            lock.withLock {
                if turns == turn { settled = level }
            }
        }
    }
}
