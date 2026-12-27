#if DEBUG
    import TailscodeCore
    import UIKit

    extension JournalViewController {
        /// `TAILSCODE_JOURNAL=written` opens the Journal on one state of a made-up day, and
        /// `TAILSCODE_JOURNAL=real` on today. `TAILSCODE_JOURNAL_SCROLL=600` goes that far down it, and
        /// `TAILSCODE_JOURNAL_SUN=0.9` holds the sun that far across the sky.
        static func openForDebug(from home: @escaping @MainActor () -> HomeViewController?) {
            let asked = ProcessInfo.processInfo.environment
            guard let state = asked["TAILSCODE_JOURNAL"] else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let home = home() else { return }
                let staged = JournalDemo.State(rawValue: state)
                let page = JournalViewController(span: staged.map { JournalDemo.reading($0).span } ?? .today(), demo: staged)
                if let workspace = home.workspace {
                    workspace.show(place: page)
                } else {
                    home.navigationController?.pushViewController(page, animated: false)
                }
                let far = asked["TAILSCODE_JOURNAL_SCROLL"].flatMap(Double.init), sun = asked["TAILSCODE_JOURNAL_SUN"].flatMap(Double.init)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    if let sun { page.tourSun(to: sun) }
                    if let far, far > 0 { page.tourScroll(to: far) }
                }
            }
        }
    }
#endif
