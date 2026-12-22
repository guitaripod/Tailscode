import CodingAgentKit
import Foundation

/// A level picked while the agent works reaches the turn under way: the server ends the turn's
/// step once its tools have answered and carries on at the new level (`setLiveEffort`, the
/// bridge's `POST /sessions/:id/effort`). The agent's face keeps the power the last message went
/// out at (`SentEffort`), because a message going out is what transforms it; the box's ring and
/// these words are what answer the pick.
public enum RunningEffort {
    /// What a pick said once the server answered: the level as the pill spells it, and when the
    /// turn takes it in. A level the server could not take now, ultracode (which a message
    /// summons) and the server deciding are the next message's, which carries them anyway. The
    /// face's form is never named here: it changes only when a message goes out.
    public static func said(_ level: String, applies: LiveEffort?) -> String {
        if EffortVocabulary.entry(level)?.role == .power {
            return Localized.text("%@ from your next message", Ultracode.menuTitle)
        }
        switch applies {
        case .nextStep: return Localized.text("Effort %@ from its next step", level)
        case .nextTurn, nil: return Localized.text("Effort %@ from your next message", level)
        }
    }

    /// Whether a pick is one a running turn can take without a message: a level of the model's
    /// own, never the server deciding and never ultracode, which a message summons.
    public static func isSendable(_ level: String?) -> Bool {
        guard let level, let entry = EffortVocabulary.entry(level) else { return level?.isEmpty == false }
        return entry.role != .power && entry.role != .automatic
    }

    /// Carries the picks made while a turn runs to its server: one request once the hand has
    /// paused (`EffortVoice.settle`), one at a time, so a slide along the rail or a charge
    /// through five rungs is one change and the last pick is the one the turn ends up at. A
    /// pick of the level the turn already runs at sends and says nothing; one the turn cannot
    /// take without a message is only said.
    public final class Courier: @unchecked Sendable {
        public typealias Send = @Sendable (String) async throws -> LiveEffort
        public typealias Sleeper = @Sendable (TimeInterval) async -> Void

        private let delay: TimeInterval
        private let sleeper: Sleeper
        private let send: Send
        private let said: @Sendable (String) -> Void
        private let lock = NSLock()
        private var generation = 0
        private var line: Task<Void, Never>?
        private var settled: String?
        private var turns = 0

        /// `said` is handed the words for each pick the server answered, on whatever thread the
        /// answer came in on; a client moves them to its interface's thread.
        public init(
            settle: TimeInterval = EffortVoice.settle,
            sleeper: @escaping Sleeper = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
            send: @escaping Send, said: @escaping @Sendable (String) -> Void
        ) {
            self.delay = settle
            self.sleeper = sleeper
            self.send = send
            self.said = said
        }

        /// A level picked while a turn runs at `turnRunsAt` (the level its message went out at,
        /// nil when unknown).
        public func note(_ level: String?, turnRunsAt: String?) {
            let mine = lock.withLock { () -> Int in
                generation += 1
                return generation
            }
            guard let level, !level.isEmpty else { return }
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
            let applies: LiveEffort? = RunningEffort.isSendable(level) ? try? await send(level) : .nextTurn
            let latest = lock.withLock { () -> Bool in
                if applies == .nextStep, turns == turn { settled = level }
                return generation == mine
            }
            guard latest else { return }
            said(RunningEffort.said(level, applies: applies))
        }
    }
}
