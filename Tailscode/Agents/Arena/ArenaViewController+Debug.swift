#if DEBUG
    import UIKit

    extension ArenaViewController {
        var tourPeekScrollView: UIScrollView? { peek?.scrollView }

        /// The peek of the fighter whose chat is called `title`, or of the first one working when
        /// none is.
        func tourOpenPeek(titled title: String) {
            let tiles = wall.tiles
            guard let tile = tiles.first(where: { $0.title == title }) ?? tiles.first(where: { $0.state == .working })
                ?? tiles.first
            else { return }
            presentPeek(tile.id)
        }

        func tourDismissPeek() async {
            guard let peek else { return }
            await withCheckedContinuation { continuation in
                peek.dismiss(animated: true) { continuation.resume() }
            }
        }

        /// The screenshot launch argument `--agent-peek`: the peek of a working fighter, once the
        /// fight has its cast.
        func openForDebug(peek wantsPeek: Bool) {
            guard wantsPeek else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                self?.tourOpenPeek(titled: "Fix reconnect test")
            }
        }
    }
#endif
