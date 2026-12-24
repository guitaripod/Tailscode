import Foundation

/// What the system holds about an app's own login item. `needsApproval` is registered but blocked
/// until the person allows it in System Settings, which is a different thing from off and is the
/// one state that cannot be fixed from inside the app.
public enum LoginItemState: Equatable, Sendable {
    case off
    case on
    case needsApproval
    case unavailable
}

/// The system's side of a login item. Both calls ask another process and wait for its answer, for
/// as long as that process takes.
public protocol LoginItemSystem: Sendable {
    func state() -> LoginItemState
    func setRegistered(_ on: Bool) throws
}

/// The only way the login item is asked about or changed: on a queue of its own, one call at a
/// time and in the order asked, so a system that is slow to answer never holds up the thread the
/// app draws on. `answer` is called on that queue with what the system holds afterwards, and with
/// the error of a change that failed.
public final class LoginItemDesk: @unchecked Sendable {
    private let queue = DispatchQueue(label: "tailscode.login-item", qos: .userInitiated)
    private let system: any LoginItemSystem
    private let answer: @Sendable (LoginItemState, (any Error)?) -> Void
    private let lock = NSLock()
    private var readWaits = false

    public init(
        system: any LoginItemSystem,
        answer: @escaping @Sendable (LoginItemState, (any Error)?) -> Void
    ) {
        self.system = system
        self.answer = answer
    }

    /// Asks what the system holds now. Asks made while one is still waiting its turn are that one.
    public func read() {
        guard claimRead() else { return }
        queue.async { [self] in
            releaseRead()
            answer(system.state(), nil)
        }
    }

    public func setRegistered(_ on: Bool) {
        queue.async { [self] in
            do {
                try system.setRegistered(on)
                answer(system.state(), nil)
            } catch {
                answer(system.state(), error)
            }
        }
    }

    private func claimRead() -> Bool {
        lock.withLock {
            defer { readWaits = true }
            return !readWaits
        }
    }

    private func releaseRead() {
        lock.withLock { readWaits = false }
    }
}
