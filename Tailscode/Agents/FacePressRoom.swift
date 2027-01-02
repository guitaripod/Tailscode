import Foundation
import MidgarCore
import TailscodeMetal

/// Has the faces printed away from the main thread, one beat at a time. Nobody is called when a beat is done: the clock
/// looks for it as it comes round again, so a dozen faces never wake the main thread more often than the clock does.
final class FacePressRoom: @unchecked Sendable {
    private enum State {
        case idle, busy
        case done([FacePrinter.Print])
    }

    private let queue = DispatchQueue(label: "com.guitaripod.tailscode.faces.print", qos: .utility)
    private let lock = NSLock()
    private var state = State.idle
    private var printer: FacePrinter?
    private var isReadyNow = false
    /// How many beats in a row the GPU has refused.
    private var refusals = 0
    /// How many of those it takes to leave the faces to the painters, and for how many seconds before it is asked again:
    /// an app on its way out of sight is refused a beat or two, and one that is out of sight asks for nothing.
    private static let patience = 8, rest = 20.0

    /// Whether there is a GPU that has been made ready for this.
    var isReady: Bool { lock.withLock { isReadyNow } }
    var isBusy: Bool { lock.withLock { if case .idle = state { false } else { true } } }

    init() {
        queue.async { [self] in
            printer = FacePrinter()
            lock.withLock { isReadyNow = printer != nil }
        }
    }

    /// Prints `orders`, which nobody may ask for before the last ones were taken.
    func print(_ orders: [FacePrinter.Order]) {
        lock.withLock { state = .busy }
        queue.async { [self] in
            guard let printer else { return finish([]) }
            printer.print(orders) { [weak self] in self?.finish($0) }
        }
    }

    private func finish(_ prints: [FacePrinter.Print]) {
        let isWorn = lock.withLock {
            state = .done(prints)
            refusals = !prints.isEmpty && prints.allSatisfy(\.failed) ? refusals + 1 : 0
            guard refusals >= Self.patience else { return false }
            (refusals, isReadyNow) = (0, false)
            return true
        }
        guard isWorn else { return }
        MidgarLog.notice("faces: the GPU refused \(Self.patience) beats in a row, painted for \(Int(Self.rest)) s", category: .performance)
        queue.asyncAfter(deadline: .now() + Self.rest) { [self] in lock.withLock { isReadyNow = printer != nil } }
    }

    /// What was printed since the last look, once.
    func take() -> [FacePrinter.Print]? {
        lock.withLock {
            guard case .done(let prints) = state else { return nil }
            state = .idle
            return prints
        }
    }

    /// Lets go of the sheet and the pages, for a phone that is short of memory.
    func release() { queue.async { [self] in printer?.release() } }
}
