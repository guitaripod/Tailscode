#if DEBUG
    import AgentTestSupport
    import AppKit
    import CodingAgentKit
    import QuartzCore
    import TailscodeCore

    /// `TAILSCODE_FILM=<scene>` beside `--shot-live` plays one short scene of the Mac app by itself, made to be filmed for the store:
    /// `allow` types a sentence, sends it and says yes when the agent asks, `split` has one more agent at work beside it every
    /// moment until there are three, `diff` reads a change, `quickask` asks from over another app, `terminal` uses a shell, `models` moves the chat to a
    /// model on a machine's own graphics card and `usage` reads the limits. What is said is the iPhone's (`FilmTalk`).
    ///
    /// A scene is set at life speed. From `roll` on it is played a frame at a time (`FilmClock`), and so are the answers of the
    /// machines in it, and filmed into `TAILSCODE_FILM_TAKE` (`LiveFilm`): of the display, what lies in `TAILSCODE_FILM_BOUNDS`
    /// (`x,y,w,h` in points from its top left). A file beside the take says at which second of it each moment came that a film is
    /// cut by.
    @MainActor
    final class FilmScenes {
        private static let environment = ProcessInfo.processInfo.environment
        static let isAsked = environment["TAILSCODE_FILM"] != nil
        /// Whether a scene is being played, which the launch that films it waits for before it ends.
        private(set) static var isPlaying = false

        /// No model is asked to tidy what is filmed: the Mac's own takes one reply at a time and rests in between, on a clock that is not
        /// slowed, so an answer would come seconds after it was written, and in words of its own. The answer still counts as one that
        /// was watched, so it is written into the chat as it is on a Mac whose model has looked at it, and not pasted. Nor does one
        /// guess what is asked next: the demo's guess is in English in every language.
        static func playIfRequested(in main: MainWindowController) {
            guard let scene = environment["TAILSCODE_FILM"] else { return }
            isPlaying = true
            CleanDesk.shared.isMuted = true
            NeuralGistDesk.shared.isMuted = true
            ComposerPrediction.isMuted = true
            CleanDesk.shared.noteLive(key: FilmTalk.answerKey)
            Task {
                await FilmScenes(main: main).play(scene)
                isPlaying = false
            }
        }

        private let main: MainWindowController
        private var film: LiveFilm?
        private var moments: [String: Double] = [:]

        private init(main: MainWindowController) { self.main = main }

        private var composer: ComposerView { main.transcript.composer }

        /// The app is told that it has the machine to itself, because one that other work keeps busy would show fewer chats, and no
        /// face leaves its place to power up: a film is about the work.
        private func play(_ scene: String) async {
            Seatbelts.shared.force(.calm)
            PowerStore.update { $0.isOn = false }
            await wait(4)
            switch scene {
            case "allow": await allow()
            case "split": await split()
            case "diff": await diff()
            case "quickask": await quickAsk()
            case "terminal": await terminal()
            case "models": await models()
            case "usage": await usage()
            default: print("FILM no scene \(scene)")
            }
            await cut()
        }

        /// One sentence typed, sent and worked on, a yes before the last step, and the answer.
        private func allow() async {
            let talk = FilmTalk.race.asking.byTheListed
            let machine = open(talk)
            await wait(2)
            composer.takeFocus()
            await wait(0.5)
            await type(talk.ask) { composer.insertText($0) }
            await wait(0.5)
            await roll()
            await wait(0.6)
            send(talk, to: machine)
            mark("sent")
            for _ in 0..<600 where main.transcript.lastState?.pendingPermissions.isEmpty != false { await wait(0.02) }
            mark("asked")
            await wait(1.6)
            main.perform(.allowOnce)
            mark("allowed")
            await wait(3.7)
        }

        /// A chat at work, and one more beside it every moment until there are three.
        private func split() async {
            main.setPane(.sidebar, shown: false)
            let talks = [FilmTalk.race, .mirrored, .processes]
            begin(talks[0])
            await wait(0.8)
            await roll()
            for (n, talk) in talks.enumerated().dropFirst() {
                await wait(0.75)
                main.splitPanes.splitActive(axis: .horizontal)
                main.splitPanes.arrange(.sideBySide)
                begin(talk)
                mark("\(n + 1)")
            }
            await wait(5.8)
        }

        /// A file that a turn changed, opened over the chat and read.
        private func diff() async {
            await wait(2)
            await roll()
            await wait(0.8)
            main.presentDemoDiff(for: main.transcript)
            LiveShot.arrange()
            mark("patch")
            await wait(1.4)
            await glide(Self.list(in: GitDiffWindowController.self), by: 420, seconds: 2)
            mark("read")
            await wait(1.6)
        }

        /// A question asked over another app, which is in front again once it is sent. It takes as long to write in every language, or
        /// a film would be longer than the store lets it be in some.
        private func quickAsk() async {
            main.window?.alphaValue = 0
            await wait(1)
            await roll()
            await wait(0.8)
            main.presentQuickAsk()
            LiveShot.arrange()
            mark("up")
            await wait(0.9)
            let panel = QuickAskPanel.frontmost
            let ask = FilmTalk.mirrored.ask
            await type(ask, every: 0.9 / Double(ask.count)) { panel?.editor.insertAtCaret($0) }
            await wait(0.7)
            panel?.submit()
            mark("sent")
            await wait(1.4)
        }

        /// What the agent fixed is checked by hand, in the machine's own shell under the chat.
        private func terminal() async {
            open(FilmTalk.race.checkedByHand)
            await wait(1)
            _ = main.driveTerminal("show")
            await wait(2)
            main.transcript.scrollToBottom()
            await wait(1)
            await roll()
            await wait(0.4)
            for (line, rest) in [("git status", 0.8), ("swift test", 2.2)] {
                await type(line, every: 0.045) { _ = main.driveTerminal("type=\($0)") }
                await wait(0.2)
                _ = main.driveTerminal("enter")
                await wait(rest)
                mark(line)
            }
        }

        /// Every model that the chat's machine can run, and the chat moved from a cloud's to one on the machine's own graphics card.
        private func models() async {
            let talk = FilmTalk.processes.answeredByACloud
            open(talk)
            await wait(2.5)
            main.transcript.scrollToBottom()
            await wait(1)
            await roll()
            await wait(0.6)
            guard let window = main.window else { return }
            let own = ModelSelection(providerID: "ollama", modelID: FilmTalk.processes.model)
            let sheet = ModelChooserSheet.present(
                ModelChooserOrder(
                    sources: FilmTalk.fleet, selected: ModelSelection(providerID: "anthropic", modelID: talk.model), reached: Set(FilmTalk.recent + [own])
                ) { [composer] in composer.handleModelPick($0) }, on: window)
            mark("open")
            await wait(1.5)
            guard let row = sheet.chooser.rows.firstIndex(where: { $0.selection == own }) else { return print("FILM no \(own.modelID)") }
            sheet.move(by: row - sheet.chooser.cursor)
            mark("own")
            await wait(0.9)
            sheet.pick(sheet.chooser.rows[row])
            mark("picked")
            await wait(1.6)
        }

        /// The limits of every plan, then the month in numbers.
        private func usage() async {
            await wait(1)
            await roll()
            await wait(0.6)
            main.presentUsageWindow()
            LiveShot.arrange()
            mark("open")
            await wait(1.4)
            await glide(Self.list(in: UsageWindowController.self), by: 420, seconds: 1.6)
            mark("read")
            await wait(0.8)
        }

        /// The chat of `talk` in the pane in front, and the machine that has it.
        @discardableResult private func open(_ talk: FilmTalk) -> MockBackend {
            var talk = talk
            talk.isLed = true
            let backend = talk.backend
            let machine = DemoWorld.profiles.first { $0.name == talk.machine } ?? DemoWorld.claudeProfile
            main.handleOpen(
                SessionEntry(
                    profileID: machine.id, profileName: machine.name, host: machine.baseURL.host ?? machine.name, backendType: talk.agent,
                    session: talk.session), backend: backend)
            return backend
        }

        /// The same, with its sentence sent as soon as it is there.
        private func begin(_ talk: FilmTalk) {
            let machine = open(talk)
            composer.fill(with: talk.ask)
            send(talk, to: machine)
        }

        /// Sends the sentence that stands in the box, and has the machine answer it by the clock of the film.
        private func send(_ talk: FilmTalk, to machine: MockBackend) {
            composer.sendNow()
            Task {
                var due = CACurrentMediaTime()
                for step in talk.turn {
                    due += step.delay / .seconds(1)
                    await wait(until: due)
                    machine.say(step.event, in: talk.session.id)
                }
            }
        }

        /// Each letter has its own moment, so that they keep their pace where one falls between two frames.
        private func type(_ words: String, every seconds: Double = 0.024, into box: (String) -> Void) async {
            let began = CACurrentMediaTime()
            for (n, letter) in words.enumerated() {
                box(String(letter))
                await wait(until: began + seconds * Double(n + 1))
            }
        }

        private func wait(_ seconds: Double) async { await wait(until: CACurrentMediaTime() + seconds) }

        /// Waits by the clock of the film, once there is one, until the frame that is nearest.
        private func wait(until due: CFTimeInterval) async {
            while true {
                let left = due - CACurrentMediaTime()
                if FilmClock.isLed {
                    guard left > 0.5 / FilmClock.rate else { return }
                    await FilmClock.next()
                } else {
                    guard left > 0 else { return }
                    try? await Task.sleep(for: .seconds(left))
                }
            }
        }

        /// Slides a list the way two slow fingers do.
        private func glide(_ list: NSScrollView?, by distance: CGFloat, seconds: Double) async {
            guard let list, film != nil else { return }
            let clip = list.contentView
            let from = clip.bounds.origin.y
            let far = max(from, (list.documentView?.frame.height ?? 0) + clip.contentInsets.bottom - clip.bounds.height)
            let to = min(from + distance, far)
            let began = CACurrentMediaTime()
            while true {
                let part = min(1, (CACurrentMediaTime() - began) / seconds)
                clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: from + (to - from) * (0.5 - cos(part * .pi) / 2)))
                list.reflectScrolledClipView(clip)
                if part >= 1 { return }
                await FilmClock.next()
            }
        }

        /// What there is to slide in the window of this kind.
        private static func list(in kind: NSWindowController.Type) -> NSScrollView? {
            NSApp.windows.first { $0.windowController?.isKind(of: kind) == true }?.contentView.flatMap(list(in:))
        }

        private static func list(in view: NSView) -> NSScrollView? {
            if let list = view as? NSScrollView, (list.documentView?.frame.height ?? 0) > list.contentView.bounds.height { return list }
            for child in view.subviews { if let found = list(in: child) { return found } }
            return nil
        }

        /// Starts the film, and plays what follows at its pace.
        private func roll() async {
            guard let file = Self.environment["TAILSCODE_FILM_TAKE"], let screen = LiveShot.screen,
                let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return print("FILM no display and no file") }
            let told = (Self.environment["TAILSCODE_FILM_BOUNDS"] ?? "").split(separator: ",").compactMap { Double($0) }
            let part = told.count == 4 ? CGRect(x: told[0], y: told[1], width: told[2], height: told[3]) : CGRect(origin: .zero, size: screen.frame.size)
            FilmClock.lead()
            LiveShot.redraw()
            LiveShot.keepDrawing { [weak self] in self?.film?.refresh() }
            do {
                film = try await LiveFilm(of: part, on: CGDirectDisplayID(number.uint32Value), to: URL(fileURLWithPath: file))
            } catch {
                print("FILM \(error)")
            }
            mark("roll")
            await wait(0.3)
        }

        /// Says that the scene has come to this moment.
        private func mark(_ name: String) { moments[name] = CACurrentMediaTime() - (film?.began ?? 0) }

        /// Ends the film, and leaves its moments beside it.
        private func cut() async {
            guard let film, let file = Self.environment["TAILSCODE_FILM_TAKE"] else { return }
            mark("cut")
            let told = URL(fileURLWithPath: file).deletingPathExtension().appendingPathExtension("json")
            do {
                try await film.end(still: LiveShot.path.map(URL.init(fileURLWithPath:)))
                try JSONSerialization.data(withJSONObject: moments, options: [.sortedKeys, .prettyPrinted]).write(to: told)
                print("FILM \(file), \(FilmClock.frame) frames in \(Int(film.took)) s")
            } catch {
                print("FILM \(error)")
            }
        }
    }

    extension FilmTalk {
        /// The same talk with the model of the demo's chat about it, which stays the chosen one in the list beside it.
        fileprivate var byTheListed: FilmTalk {
            var talk = self
            talk.model = "claude-fable-5"
            return talk
        }

        /// The same talk after its answer, which a cloud's model gave.
        fileprivate var answeredByACloud: FilmTalk {
            var talk = self
            talk.model = "claude-opus-5"
            talk.isAnswered = true
            return talk
        }

        /// The same talk after its answer, in the folder that the shell of the demo's machine starts in.
        fileprivate var checkedByHand: FilmTalk {
            var talk = byTheListed
            talk.isAnswered = true
            talk.folder = "/Users/demo/dev/pulse-server"
            return talk
        }
    }
#endif
