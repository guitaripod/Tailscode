#if DEBUG
    import AppKit
    import TailscodeCore

    /// Hears the native menus that come up. One keeps the app to itself for as long as it is up, so nothing
    /// that works the app without a hand can go on until it is put away again, which this does too.
    @MainActor
    final class MenuEar {
        /// The menu that came up last, and the titles in it, which some are only given on their way up.
        private(set) var menu: NSMenu?
        private(set) var rows: [String] = []
        private var watch: (any NSObjectProtocol)?

        /// Puts each menu away `stays` seconds after it has come, once `look` has had its turn at it.
        init(stays: TimeInterval = 0, look: @escaping @MainActor () -> Void = {}) {
            watch = NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
            ) { [weak self] note in
                let menu = (note.object as? NSMenu).map(WeakBox.init)
                MainThread.call { menu?.value.map { self?.came($0, stays: stays, look: look) } }
            }
        }

        private func came(_ menu: NSMenu, stays: TimeInterval, look: @escaping @MainActor () -> Void) {
            guard menu.supermenu == nil else { return }
            self.menu = menu
            rows = []
            let end = Timer(timeInterval: stays, repeats: false) { [weak self] _ in
                MainThread.call {
                    self?.rows = self?.menu?.items.map(\.title) ?? []
                    look()
                    self?.menu?.cancelTrackingWithoutAnimation()
                }
            }
            RunLoop.main.add(end, forMode: .common)
        }

        func rest() {
            watch.map(NotificationCenter.default.removeObserver)
            watch = nil
        }
    }
#endif
