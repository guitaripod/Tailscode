import Foundation
import TailscodeCore

/// Tells whatever draws power that a person set it otherwise, a moment after their hand has stopped:
/// a slider in Settings changes it many times a second, and every ring and face behind the page would
/// be drawn again for each. The page's own stage follows the hand itself. Lets go of the watch when it
/// is let go of.
@MainActor
final class PowerWatch: NSObject {
    private let changed: @MainActor () -> Void
    private var pending: DispatchWorkItem?
    private static let settles = 0.12

    init(_ changed: @escaping @MainActor () -> Void) {
        self.changed = changed
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: PowerStore.didChange, object: nil)
    }

    @objc private func moved() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.changed() }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settles, execute: work)
    }
}
