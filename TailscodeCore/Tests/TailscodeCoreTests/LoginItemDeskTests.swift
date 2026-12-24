import Foundation
import Testing

@testable import TailscodeCore

/// A system that keeps its answer back until the test lets it go, the way `smd` did on the Mac
/// that froze. It gives up after a few seconds, so a caller that waits on it fails the test
/// rather than hanging it.
private final class StalledLoginItems: LoginItemSystem, @unchecked Sendable {
    struct Refused: Error {}

    private let gate = DispatchSemaphore(value: 0)
    private let asked = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var registered = false
    private var reads = 0
    private var answeredUnreleased = false
    let refusesChanges: Bool

    init(refusesChanges: Bool = false) {
        self.refusesChanges = refusesChanges
    }

    func state() -> LoginItemState {
        asked.signal()
        let timedOut = gate.wait(timeout: .now() + 3) == .timedOut
        gate.signal()
        return lock.withLock {
            reads += 1
            if timedOut { answeredUnreleased = true }
            return registered ? .on : .off
        }
    }

    func setRegistered(_ on: Bool) throws {
        if refusesChanges { throw Refused() }
        lock.withLock { registered = on }
    }

    func waitUntilAsked() -> Bool { asked.wait(timeout: .now() + 3) == .success }
    func release() { gate.signal() }
    var readCount: Int { lock.withLock { reads } }
    var everGaveUp: Bool { lock.withLock { answeredUnreleased } }
}

private final class Answers: @unchecked Sendable {
    private let arrived = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var held: [(state: LoginItemState, failed: Bool)] = []

    func take(_ state: LoginItemState, _ failure: (any Error)?) {
        lock.withLock { held.append((state, failure != nil)) }
        arrived.signal()
    }

    func wait(for count: Int) -> Bool {
        (0..<count).allSatisfy { _ in arrived.wait(timeout: .now() + 5) == .success }
    }

    var states: [LoginItemState] { lock.withLock { held.map(\.state) } }
    var failures: [Bool] { lock.withLock { held.map(\.failed) } }
}

@Suite struct LoginItemDeskTests {
    @Test func askingDoesNotWaitForTheSystem() {
        let system = StalledLoginItems()
        let answers = Answers()
        let desk = LoginItemDesk(system: system, answer: answers.take)

        desk.read()
        desk.setRegistered(true)
        #expect(answers.states.isEmpty)

        system.release()
        #expect(answers.wait(for: 2))
        #expect(answers.states == [.off, .on])
        #expect(!system.everGaveUp)
    }

    @Test func asksMadeWhileTheSystemStallsAreAskedOnce() {
        let system = StalledLoginItems()
        let answers = Answers()
        let desk = LoginItemDesk(system: system, answer: answers.take)

        desk.read()
        #expect(system.waitUntilAsked())
        for _ in 0..<20 { desk.read() }
        system.release()

        #expect(answers.wait(for: 2))
        desk.setRegistered(true)
        #expect(answers.wait(for: 1))
        #expect(system.readCount == 3)
    }

    @Test func aRefusedChangeAnswersWithWhatStillHolds() {
        let system = StalledLoginItems(refusesChanges: true)
        system.release()
        let answers = Answers()
        let desk = LoginItemDesk(system: system, answer: answers.take)

        desk.setRegistered(true)

        #expect(answers.wait(for: 1))
        #expect(answers.states == [.off])
        #expect(answers.failures == [true])
    }
}
