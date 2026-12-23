import MidgarCore
import UIKit

/// What going back from a chat cost, in milliseconds since the stack began to take it away: the
/// first frame of the way back, and the moment the screen under it had the glass to itself. One
/// `journey left` line in the `performance` log per exit, the counterpart of ``OpenTimeline``'s, so
/// a slow way out of a chat on a phone in a pocket says so. A swipe that is broken off says nothing.
@MainActor
final class ExitTimeline {
    private let start = CACurrentMediaTime()
    private let byFinger: Bool
    private var framed: CFTimeInterval?
    private var frame: NextFrame?

    init(byFinger: Bool) {
        self.byFinger = byFinger
        frame = NextFrame { [weak self] in self?.showed() }
    }

    private func showed() {
        framed = CACurrentMediaTime()
        #if DEBUG
            MainSampler.shared?.report("chat left", since: start, every: 5)
        #endif
    }

    func report(session: String) {
        let gone = milliseconds(to: CACurrentMediaTime())
        MidgarLog.info(
            "journey left session=\(session) finger=\(byFinger) frame=\(framed.map(milliseconds(to:)) ?? gone) gone=\(gone)",
            category: .performance)
    }

    private func milliseconds(to moment: CFTimeInterval) -> Int { Int(((moment - start) * 1000).rounded()) }
}
