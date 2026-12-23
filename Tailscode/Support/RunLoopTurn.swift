import UIKit

enum RunLoopTurn {
    /// Runs `work` after the turn that asks has finished and the run loop has had its moment: the
    /// timer is set from a block queued behind everything this turn still has to do, so it cannot
    /// have fired by the time that work ends, and a slice of work that follows another is never
    /// glued to it the way two blocks on the main queue would be.
    static func next(_ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async {
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(1)) {
                MainActor.assumeIsolated { work() }
            }
        }
    }

    /// The same for work nobody waits on, which also waits for the hand: while a finger is on a list,
    /// or the list still glides from one, the run loop is in its tracking mode and this never runs,
    /// so what is made ahead of a press is never made out of the frames of a scroll.
    static func whenStill(_ work: @escaping @MainActor () -> Void) {
        next {
            RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated { work() } }
        }
    }

    /// The same for what a screen has made ahead of its own presses: it also waits for a page that
    /// is sliding in or away to rest, and is dropped when the screen has gone by then.
    @MainActor
    static func whenStill(over screen: UIViewController, _ work: @escaping @MainActor () -> Void) {
        whenStill { [weak screen] in
            guard let screen, screen.viewIfLoaded?.window != nil else { return }
            guard let moving = screen.transitionCoordinator else { return work() }
            let waits = moving.animate(alongsideTransition: nil) { [weak screen] _ in
                guard let screen else { return }
                whenStill(over: screen, work)
            }
            if !waits { work() }
        }
    }
}
