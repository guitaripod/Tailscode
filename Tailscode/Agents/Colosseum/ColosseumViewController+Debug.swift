#if DEBUG
    import MidgarCore
    import TailscodeCore
    import TailscodeMetal
    import UIKit

    extension ColosseumViewController {
        var tourPeekScrollView: UIScrollView? { peek?.scrollView }

        /// The closer look at the agent whose chat is called `title`, or at the first one working.
        func tourOpenPeek(titled title: String) {
            let tiles = feed.news.wall.tiles
            guard let tile = tiles.first(where: { $0.title == title }) ?? tiles.first(where: { $0.state == .working }) ?? tiles.first else { return }
            look(at: tile.id, beside: world.controls.first { $0.agent == tile.id }?.rect.rect)
        }

        func tourDismissPeek() async {
            guard let peek else { return }
            await withCheckedContinuation { done in peek.dismiss(animated: true) { done.resume() } }
        }

        func tourLeave() async { await withCheckedContinuation { done in leave { done.resume() } } }

        /// The screenshot launch argument `--agent-peek`: a closer look once the war has its cast.
        func openForDebug(peek wantsPeek: Bool) {
            guard wantsPeek else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                self?.tourOpenPeek(titled: "Fix reconnect test")
            }
        }

        /// `TAILSCODE_COLOSSEUM_DO` plays a script once it stands, a verb and a second each:
        /// `3:hold=0.5;5:drop;6:leave`. `hold` has the globe in a hand that far open, `drop` lets it
        /// go, `turn=landscape` turns the device, `room=raid` is in the raid whichever room was left last
        /// (`room` alone goes to the other one), `dim`, `style`, `peek`, `open`, `leave`, `approve` and
        /// `deny` do what their buttons do, and `picture` writes the world to Documents.
        func stageIfAsked() {
            ColosseumBench.startIfAsked(
                on: world, home: { [weak self] in self.flatMap { $0.door.wayOut($0.view)?.rect } },
                say: { MidgarLog.notice($0, category: .performance) })
            guard let script = ProcessInfo.processInfo.environment["TAILSCODE_COLOSSEUM_DO"], !Self.hasStaged else { return }
            Self.hasStaged = true
            for line in script.split(separator: ";") {
                let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
                guard parts.count == 2, let at = Double(parts[0]) else { continue }
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(at))
                    self?.stage(parts[1])
                }
            }
        }

        private static var hasStaged = false

        private func stage(_ line: String) {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            let asks = feed.news.wall.tiles.first { $0.ask?.isApproval == true }?.id
            MidgarLog.info("colosseum stages \(line)", category: .ui)
            switch parts[0] {
            case "hold":
                let share = Double(parts.last ?? "") ?? 0.5
                passage.isHeld = true
                cover(false)
                let step = door.wayOut(view)
                world.hold(share, aside: CGPoint(x: 60 * (1 - share), y: 160 * (1 - share)), from: step?.rect, of: step?.window)
            case "drop": letGo(leaving: parts.last == "home", speed: 0)
            case "dim": world.rest()
            case "style": ColosseumStyleViewController.present(from: self)
            case "peek": tourOpenPeek(titled: "Fix reconnect test")
            case "leave": leave()
            case "room": go(to: parts.last.flatMap(ColosseumRoom.init(rawValue:)) ?? style.room.other)
            case "turn":
                view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: parts.last == "portrait" ? .portrait : .landscapeRight))
            case "open": if let first = feed.news.wall.tiles.first?.id { openChat(first) }
            case "approve": if let asks { approve(asks, ask: feed.news.tile(asks)?.ask?.id) }
            case "deny": if let asks { deny(asks, ask: feed.news.tile(asks)?.ask?.id) }
            case "picture":
                world.picture { image in
                    guard let image, let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
                    try? UIImage(cgImage: image).pngData()?.write(to: folder.appendingPathComponent("colosseum.png"))
                }
            default: break
            }
        }
    }
#endif
