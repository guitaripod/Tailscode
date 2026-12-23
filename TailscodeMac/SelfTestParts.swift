import Foundation
import TailscodeCore

/// The watchdog's reports, kept from its own queue.
final class SelfTestEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var held: [(StallWatch.Event, MainThreadState?)] = []

    func add(_ event: StallWatch.Event, _ state: MainThreadState?) {
        lock.lock()
        held.append((event, state))
        lock.unlock()
    }

    func clear() {
        lock.lock()
        held = []
        lock.unlock()
    }

    var events: [(StallWatch.Event, MainThreadState?)] {
        lock.lock()
        defer { lock.unlock() }
        return held
    }
}

/// A count bumped from whatever thread a callback lands on.
final class SelfTestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func bump() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

struct SelfTestFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
