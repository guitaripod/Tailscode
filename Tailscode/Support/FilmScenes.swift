import AVKit
import AgentTestSupport
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore
import UIKit
import UserNotifications

#if DEBUG
    /// `TAILSCODE_FILM=<scene>` plays one short scene of the app by itself, made to be filmed for the landing page and
    /// the store: `race`, `game` and `clip` type, send and answer one sentence each in a chat of their own (`FilmTalk`),
    /// `allow` answers one that asks before its last step, `voice` speaks one and `show` sends one with a picture, `diff`
    /// reads a change,
    /// `terminal` uses a shell, `models` looks through them, `usage` reads the limits, `board` goes over every machine, and
    /// `ask` and `night` run turns on the Lock Screen, `guests` has two models talk to each other (`FilmGuests`), and `model`
    /// turns, names and changes a 3D model in the chat (`FilmModel`), and `robot` has one made there and turns it by hand. A scene is set first and then waits for a file named `roll` in
    /// `TAILSCODE_CUE_DIR`, so a recording holds nothing else, and leaves `cut` there when it is over. On the way it leaves
    /// a file for each moment a film is cut by, with the time it came, and `TAILSCODE_FILM_END` names the one it need not
    /// go past. `MIDGAR_FILM_SLOW` slows all of it that is filmed, the scripted answers too. For a photograph `TAILSCODE_FILM_STILL` names
    /// the moment a scene stops at: `said` in `voice`, `own` in `models`, `top` in `usage` and `board`, `patch` in `diff`.
    /// Then come `later`, a question set for every weekday morning, and `approve`, a chat that waits for a yes, which are
    /// photographed only. `TAILSCODE_FILM_WORDS` names what the chats say in another language (`FilmWords`).
    @MainActor
    final class FilmScenes {
        private static let scene = ProcessInfo.processInfo.environment["TAILSCODE_FILM"]
        private static let still = ProcessInfo.processInfo.environment["TAILSCODE_FILM_STILL"]
        private static let end = ProcessInfo.processInfo.environment["TAILSCODE_FILM_END"]
        private static var playing: FilmScenes?

        static func runIfRequested(in window: UIWindow) {
            guard let scene else { return }
            let film = FilmScenes(window: window)
            playing = film
            Task { await film.play(scene) }
        }

        private let window: UIWindow
        private let dot = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        /// Every window that came on screen, the keyboard's among them.
        private let windows = NSHashTable<UIWindow>.weakObjects()

        private init(window: UIWindow) {
            self.window = window
            windows.add(window)
            NotificationCenter.default.addObserver(self, selector: #selector(cameOnScreen(_:)), name: UIWindow.didBecomeVisibleNotification, object: nil)
        }

        private var workspace: WorkspaceSplitViewController? { window.rootViewController as? WorkspaceSplitViewController }
        private var stack: UINavigationController? { workspace?.tourStack }
        private var home: HomeViewController? { workspace?.home }
        private var chat: ChatViewController? { stack?.topViewController as? ChatViewController }

        private func play(_ scene: String) async {
            pace(1)
            calm()
            await wait(3)
            tidy()
            MidgarLog.info("film: \(scene) sets", category: .ui)
            switch scene {
            case "race": await talk(.race)
            case "game": await talk(.game)
            case "clip": await clip()
            case "allow": await allow()
            case "diff": await diff()
            case "voice": await voice()
            case "show": await show()
            case "terminal": await terminal()
            case "models": await models()
            case "usage": await usage()
            case "board": await board()
            case "later": await later()
            case "approve": await approve()
            case "ask": await ask()
            case "night": await night()
            case "guests": await guests()
            case "model": await model()
            case "robot": await robot()
            default: MidgarLog.info("film: no scene \(scene)", category: .ui)
            }
            mark("cut")
            MidgarLog.info("film: \(scene) ends", category: .ui)
        }

        /// How many times slower than life the scene runs just now. While it is set nobody films it, so it sets itself as
        /// fast as a hand would.
        private var slowed = MidgarFilmPace.factor

        /// Runs what Core Animation times in every window at another pace from here on, without a jump in what is moving, and the
        /// time of day with it.
        private func pace(_ times: Double) {
            slowed = times
            FilmDay.run(slowed: times)
            for layer in windows.allObjects.map(\.layer) where layer.speed != Float(1 / times) {
                let now = CACurrentMediaTime()
                layer.timeOffset = layer.convertTime(now, from: nil)
                layer.beginTime = now
                layer.speed = Float(1 / times)
            }
        }

        /// A window that comes up while the scene is being set is not slowed yet either.
        @objc private func cameOnScreen(_ note: Notification) {
            guard let window = note.object as? UIWindow else { return }
            windows.add(window)
            Task { pace(slowed) }
        }

        /// Leaves the agents at rest, as Settings can: a film is about the work, and nothing rises over it.
        private func calm() {
            ColosseumStyleStore.save(ColosseumStyle(fight: .still, sky: .night, night: .always))
            PowerStore.update { $0.isOn = false }
            for preset in ModelPresetStore.all() { ModelPresetStore.unpinAll(preset.selection) }
            ComposerPrediction.isMuted = true
        }

        /// Puts the places away on a wide window, so that the chats and the one that is read have it to themselves.
        private func tidy() {
            guard let workspace, workspace.isShowingColumns, workspace.preferredDisplayMode == .twoBesideSecondary else { return }
            workspace.preferredSplitBehavior = .displace
            workspace.preferredDisplayMode = .oneBesideSecondary
        }

        /// Says that the scene has come to this moment, and stops it here for good when it is the one to be photographed or
        /// the last that is wanted.
        private func moment(_ name: String) async {
            mark(name)
            guard Self.still == name || Self.end == name else { return }
            mark("cut")
            while true { try? await Task.sleep(for: .seconds(60)) }
        }

        /// One sentence typed, sent and answered, in a chat that holds nothing else.
        private func talk(_ talk: FilmTalk) async {
            guard await sent(talk) != nil else { return }
            await wait(talk.seconds)
        }

        /// The same, answered by an agent that waits for a yes before its last step, and the yes it gets.
        private func allow() async {
            guard let chat = await sent(.race.asking) else { return }
            let yes = String(localized: "Allow once")
            for _ in 0..<600 {
                if Self.button(yes, in: chat.view) != nil { break }
                await wait(0.02)
            }
            await moment("asked")
            await wait(1.6)
            await press(yes, in: chat.view)
            await moment("allowed")
            await wait(FilmTalk.race.seconds / 2)
        }

        /// A new chat with the first sentence of `talk` typed into it and sent.
        private func sent(_ talk: FilmTalk) async -> ChatViewController? {
            guard let chat = open(talk) else { return nil }
            await wait(2.5)
            chat.tourSetDraft("")
            await roll()
            await wait(0.3)
            await chat.tourType(talk.ask, perCharacter: 0.024 * MidgarFilmPace.factor)
            await wait(0.45)
            chat.tourDismissKeyboard()
            chat.tourSend(talk.ask)
            chat.tourClearComposer()
            await moment("sent")
            return chat
        }

        /// Presses the button that says `title` the way a finger does.
        private func press(_ title: String, in view: UIView) async {
            guard let button = Self.button(title, in: view) else { return }
            button.isHighlighted = true
            await wait(0.22)
            button.isHighlighted = false
            button.sendActions(for: .touchUpInside)
        }

        private static func button(_ title: String, in view: UIView) -> UIButton? {
            if let button = view as? UIButton, (button.configuration?.title ?? button.currentTitle) == title { return button }
            for child in view.subviews { if let found = button(title, in: child) { return found } }
            return nil
        }

        /// A recording asked for, sent to the chat and opened there.
        private func clip() async {
            await talk(.clip)
            guard let chat, let file = Self.recording(in: chat.viewModel.state.messages) else { return }
            chat.playNamedVideo(file)
            (chat.presentedViewController as? AVPlayerViewController)?.player?.defaultRate = Float(1 / MidgarFilmPace.factor)
            await wait(4.4)
        }

        private static func recording(in messages: [ChatMessage]) -> FileReference? {
            for part in MediaMentions.expanded(messages).flatMap(\.parts) {
                if case .file(let file) = part.kind, MediaKind.of(file) == .video { return file }
            }
            return nil
        }

        /// Two models over one question: a model of one's own got it wrong, Opus is picked from the list an `@` opens and
        /// asked whether that is right, and the two settle it between them. The question is sent as a hand sends it, so the
        /// talk runs down from the top of the screen. What they say is what there is to see, so all of it is short and
        /// stands until it is read: start it with `-tailscode.activityStyle lines` and larger type
        /// (`-UIPreferredContentSizeCategoryName UICTContentSizeCategoryXXXL`).
        private func guests() async {
            let talk = FilmGuests()
            guard let chat = open(talk.backend, talk.session, on: "studio") else { return }
            await wait(1)
            chat.tourClearComposer()
            await roll()
            await wait(1.2)
            await mention(FilmGuests.call, in: chat, keystroke: 0.06, rest: 0.6)
            await wait(1)
            send(from: chat)
            await moment("called")
            await talk.say(.guest, "No. It reads the whole photo before it draws.\n\n@gemma-4 try a small one.", after: .read)
            talk.handOver(from: .guest)
            await moment("answered")
            await talk.say(.own, "Same freeze. I was wrong.\n\n@opus can you fix it?", after: .measure)
            talk.handOver(from: .own)
            await moment("admitted")
            await talk.say(.guest, "Fixed. Photos open at once.", after: .fix, .test)
            talk.rest()
            await wait(3)
        }

        /// Something made in Blender, turned where it stands in the chat, opened, a part of it named, and made again at the same
        /// angle while it is open. `TAILSCODE_MODEL` names other steps, or none. Unless one of them makes it again, whoever
        /// holds the device goes on from there, and what they send is answered with it made again.
        private func model() async {
            guard let film = FilmModel(), let chat = open(film.backend, film.session, on: "studio") else { return }
            chat.composer.clear()
            await wait(4)
            await roll()
            let steps = ProcessInfo.processInfo.environment["TAILSCODE_MODEL"] ?? "live,turn,open,turn,press:\(film.story.part),ask,remake,turn"
            for step in steps.split(separator: ",").map(String.init) {
                switch step {
                case "ask": film.ask()
                case "remake": film.remake()
                default: chat.driveModel(step)
                }
                await moment(step)
                await wait(2)
            }
            guard !steps.contains("remake") else { return }
            while chat.viewModel.state.messages.last?.role != .user { try? await Task.sleep(for: .milliseconds(50)) }
            await film.work()
        }

        /// Something asked for and made in Blender, turned where it stands in the chat, a part of it touched and asked to be
        /// changed, then opened, where it moves and is turned once all the way round. Between `rest` and `round` nothing but
        /// that turn happens and it ends where it began, so the landing page lets a visitor's own hand run it.
        private func robot() async {
            guard let film = FilmModel(isMade: false), let chat = open(film.backend, film.session, on: "studio") else { return }
            await wait(2.5)
            chat.tourSetDraft("")
            await roll()
            await wait(0.3)
            await chat.tourType(film.story.ask, perCharacter: 0.024 * MidgarFilmPace.factor)
            await wait(0.3)
            send(from: chat)
            await moment("sent")
            await film.make(for: 1.1)
            let first = await live(in: chat)
            await moment("made")
            await wait(0.5)
            await turn(first, by: 0.46, down: -0.03, seconds: 1.1)
            await turn(first, by: -0.3, down: 0.02, seconds: 0.8)
            await wait(0.2)
            chat.driveModel("press:\(film.story.part)")
            await moment("touched")
            await wait(0.7)
            for letter in film.story.change.dropFirst(chat.composer.rawText.count) {
                chat.composer.insertText(String(letter))
                await wait(0.026)
            }
            await wait(0.4)
            let before = first?.file.map(Model3DShelf.key)
            send(from: chat)
            await moment("asked")
            await film.work(for: 0.9)
            _ = await live(in: chat, after: before)
            await moment("again")
            await wait(1)
            chat.driveModel("open")
            await moment("opened")
            await wait(0.6)
            let large = await live(in: chat)
            await step(nearer: large, by: 1.36, seconds: 0.8)
            await playThrough(large)
            await moment("rest")
            await wait(0.3)
            await turn(large, by: 2, down: 0, seconds: 4.4)
            await moment("round")
            await wait(0.6)
        }

        /// The model the chat shows last, once it is drawn live, and once it is another one than `earlier`.
        private func live(in chat: ChatViewController, after earlier: String? = nil) async -> Model3DSurface? {
            for _ in 0..<600 {
                if let surface = chat.drivenModel, surface.file.map(Model3DShelf.key) != earlier {
                    if surface.isLive { return surface }
                    surface.wake()
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            return nil
        }

        /// Walks round the model as one finger does, by parts of the view's shorter side.
        private func turn(_ surface: Model3DSurface?, by across: Double, down: Double, seconds: Double) async {
            guard let surface else { return }
            let span = Double(min(surface.bounds.width, surface.bounds.height))
            await move(surface, seconds: seconds) { surface.drag(by: CGSize(width: across * span * $0, height: down * span * $0)) }
        }

        /// Brings the model nearer as two fingers do.
        private func step(nearer surface: Model3DSurface?, by factor: Double, seconds: Double) async {
            guard let surface else { return }
            await move(surface, seconds: seconds) { surface.pinch(by: pow(factor, $0)) }
        }

        /// Moves the model by one share of the way after another on the screen's own clock, slowly at both ends, and lets it
        /// go once it stands.
        private func move(_ surface: Model3DSurface, seconds: Double, by step: (Double) -> Void) async {
            let began = CACurrentMediaTime()
            let whole = MidgarFilmPace.stretched(seconds)
            var gone = 0.0
            while gone < 1 {
                await Self.nextFrame()
                let part = min(1, (CACurrentMediaTime() - began) / whole)
                let now = 0.5 - cos(part * .pi) / 2
                step(now - gone)
                gone = now
            }
            await wait(0.1)
            surface.letGo()
        }

        /// Plays the model's own movement once, from its beginning to its end, and leaves it standing.
        private func playThrough(_ surface: Model3DSurface?) async {
            guard let surface, surface.canPlay else { return }
            surface.play(true)
            var before = surface.moment
            while surface.moment >= before {
                before = surface.moment
                await Self.nextFrame()
            }
            surface.play(false)
        }

        /// Types an `@` and the start of Opus' name, takes it from the list, and types `words` after it.
        private func mention(_ words: String, in chat: ChatViewController, keystroke: Double, rest: Double) async {
            let box = chat.composer.textView
            box.becomeFirstResponder()
            await wait(rest)
            for letter in "@op" {
                box.insertText(String(letter))
                await wait(letter == "@" ? rest : keystroke * 4)
            }
            await wait(rest)
            guard let found = chat.peerCandidates.first(where: { $0.pickable && $0.chip.name == "Opus" }) else {
                MidgarLog.info("film: no Opus to call", category: .ui)
                return
            }
            chat.acceptPeer(found)
            await wait(rest / 2)
            for letter in words {
                box.insertText(String(letter))
                await wait(keystroke)
            }
        }

        private func send(from chat: ChatViewController) {
            chat.composer.triggerSend()
            chat.tourDismissKeyboard()
        }

        private func open(_ talk: FilmTalk) -> ChatViewController? { open(talk.backend, talk.session, on: talk.machine) }

        private func open(_ backend: any CodingAgentBackend, _ session: AgentSession, on machine: String) -> ChatViewController? {
            guard let stack else { return nil }
            let chat = ChatViewController(
                viewModel: ChatViewModel(backend: backend, session: session, contextID: DemoWorld.claudeProfile.id, serverName: machine))
            ChatNavigator.shared.push(chat, on: stack, animated: false)
            return chat
        }

        /// The files a turn changed, one of them opened and read to its end.
        private func diff() async {
            guard let chat = open(.change) else { return }
            await wait(1.5)
            chat.presentGit()
            await wait(0.6)
            let nav = chat.presentedViewController as? UINavigationController
            let sheet = nav?.sheetPresentationController
            sheet?.animateChanges { sheet?.selectedDetentIdentifier = .large }
            await wait(2)
            await roll()
            await wait(1.1)
            (nav?.topViewController as? GitStatusViewController)?.openFirst(.change)
            await wait(1.5)
            await moment("patch")
            await glide(nav?.topViewController?.view, by: 312, seconds: 2)
            await moment("read")
            await wait(1.6)
        }

        /// A question spoken into the composer, the words landing as they are said, then sent.
        private func voice() async {
            DictationPreferences.showsWordsLive = true
            guard let chat = open(.mirrored) else { return }
            await wait(2.5)
            chat.tourClearComposer()
            await roll()
            await wait(0.4)
            chat.composer.dictation.film(for: (Self.still == nil ? 2.9 : 60) * MidgarFilmPace.factor)
            await wait(2.9)
            await moment("said")
            await wait(1)
            await moment("heard")
            chat.tourSend(FilmTalk.mirrored.ask)
            chat.tourClearComposer()
            await wait(FilmTalk.mirrored.seconds)
        }

        /// A picture of what is wrong, sent with one sentence.
        private func show() async {
            guard let chat = open(.refused), let picture = FilmWords.prop("TAILSCODE_FILM_PICTURE") else { return }
            await wait(2.5)
            chat.tourSetDraft("")
            await roll()
            await wait(0.5)
            chat.pendingAttachments.append(PromptAttachment(mime: "image/png", filename: "Screenshot.png", data: picture))
            chat.updateAttachmentStrip()
            await wait(0.7)
            await chat.tourType(FilmTalk.refused.ask, perCharacter: 0.024 * MidgarFilmPace.factor)
            await wait(0.45)
            chat.tourDismissKeyboard()
            chat.tourSend(FilmTalk.refused.ask)
            chat.tourClearComposer()
            await wait(FilmTalk.refused.seconds)
        }

        /// The machine's own shell, typed into.
        private func terminal() async {
            guard let chat = open(.change) else { return }
            await wait(1.5)
            chat.presentTerminal()
            await wait(3)
            guard let shell = stack?.topViewController as? TerminalViewController else { return }
            keepDrawing()
            await roll()
            await wait(0.5)
            for (line, rest) in [("git status -s", 0.9), ("swift test", 2.2), ("git log --oneline -3", 1.8)] {
                for letter in line {
                    shell.stage(String(letter))
                    await wait(0.045)
                }
                await wait(0.2)
                shell.stage("\r")
                await wait(rest)
                await moment(line)
            }
            guard let workspace, workspace.isShowingColumns, Self.still != "keys" else { return }
            workspace.view.endEditing(true)
            await wait(0.8)
        }

        /// A chat on a cloud’s model, moved to one that runs on the machine’s own graphics card, which then does the work.
        private func models() async {
            guard let chat = open(.processes) else { return }
            _ = chat.viewModel.selectModel(ModelSelection(providerID: "anthropic", modelID: "claude-opus-5"))
            await wait(2.5)
            chat.tourSetDraft("")
            await roll()
            await wait(0.7)
            let picker = picker(over: chat)
            await wait(1.3)
            await glide(picker.view, by: Self.still == nil ? 330 : Self.reach, seconds: 1.4)
            await wait(0.6)
            await moment("own")
            await press("Gemma 4", in: picker)
            await wait(1.1)
            await moment("picked")
            await chat.tourType(FilmTalk.processes.ask, perCharacter: 0.024 * MidgarFilmPace.factor)
            await wait(0.35)
            chat.tourDismissKeyboard()
            chat.tourSend(FilmTalk.processes.ask)
            chat.tourClearComposer()
            await wait(FilmTalk.processes.seconds)
        }

        /// Every model the machine of `chat` can run, opened over it as its model’s button does.
        private func picker(over chat: ChatViewController) -> ModelPickerViewController {
            var order = chat.chooserOrder(context: .chat) { [weak chat] pick in chat?.chooseModel(pick.selection) }
            order.sources = FilmTalk.fleet
            order.quotas = []
            order.recents = FilmTalk.recent
            order.party = nil
            order.masters = []
            order.onMaster = nil
            let picker = ModelPickerViewController(order: order)
            chat.modelPicker = picker
            picker.onClose = { [weak chat] in chat?.modelPicker = nil }
            chat.present(ModelPickerViewController.dressed(picker, over: chat), animated: true)
            return picker
        }

        /// Presses the row named `title` the way a finger does, and picks what it holds. The finger rests long enough for
        /// the press to be seen by itself in the cut, and not as a halt in what comes after it.
        private func press(_ title: String, in picker: ModelPickerViewController) async {
            let list = picker.collectionView
            guard let list, let path = list.indexPathsForVisibleItems.first(where: { path in
                picker.dataSource.itemIdentifier(for: path).flatMap { picker.rowsByID[$0] }?.title == title
            }) else { return }
            list.cellForItem(at: path)?.isHighlighted = true
            await wait(0.3)
            list.delegate?.collectionView?(list, didSelectItemAt: path)
        }

        /// The limits of every plan, then the month in numbers.
        private func usage() async {
            await roll()
            home?.pushUsage()
            await wait(2.6)
            await moment("top")
            await glide(stack?.topViewController?.view, by: 760, seconds: 2.6)
            await wait(1.8)
        }

        /// Home, from what needs an answer down through every machine's chats.
        private func board() async {
            home?.openSession(withID: "demo-c3")
            await wait(2.5)
            stack?.popToRootViewController(animated: false)
            home?.tourResetBoard(seenAge: 300_000)
            await wait(2)
            await roll()
            await wait(1.4)
            await moment("top")
            await glide(home?.view, by: 560, seconds: 2.6)
            await moment("seen")
            await wait(1.6)
        }

        /// A question that the machine asks itself every weekday morning, on the sheet that sets it.
        private func later() async {
            home?.openSession(withID: "demo-c4")
            await wait(4)
            guard let chat, let machine = ConnectionController.shared.machines.first(where: { $0.id == chat.viewModel.contextID })
            else { return }
            AskLaterViewController.present(
                from: chat,
                context: AskLaterViewController.Context(
                    profile: machine, backend: chat.viewModel.backend, text: FilmTalk.morning, selection: chat.viewModel.displayedModel,
                    effort: chat.viewModel.displayedEffort, directory: chat.viewModel.session.directory, sessionID: nil),
                phrase: ScheduleWords.example)
            await wait(3)
            await roll()
            await wait(0.6)
        }

        /// A chat whose agent wants to change a file and waits for a yes.
        private func approve() async {
            home?.openSession(withID: "demo-c3")
            await wait(4)
            await roll()
            await wait(0.6)
        }

        /// One turn on the Lock Screen: at work, then asking to run a command, then on its way again. The script that
        /// films it drops `ask` and `go` into the cue folder between.
        private func ask() async {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            let begun = Date().addingTimeInterval(-74)
            await card("demo-c1", said("Flaky test"), "studio")
            let build = "rm -rf build && swift build -c release"
            read("demo-c1", said("Flaky test"), .tool, "Bash", 11, since: begun, brief: turn(["swift test --filter Reconnect"], done: 3, now: "Run the reconnect tests"))
            await roll()
            await cue("ask")
            var asking = turn([], done: 4, now: "Build the release")
            asking.plan = nil
            asking.ask = build
            read("demo-c1", said("Flaky test"), .approval, "Bash", 12, since: begun, brief: asking)
            notice(
                said("Flaky test"),
                NoticeWire(
                    kind: .approval, text: build, subject: "Bash", server: "studio", agent: "claudeCode",
                    glyph: NeuralGlyphWire(zones: [1, 3, 1, 5, 0, 0], active: NeuralZone.shell.rawValue, eye: NeuralTone.attention.rawValue)))
            await cue("go")
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
            read("demo-c1", said("Flaky test"), .tool, "Bash", 12, since: begun, brief: turn(["swift test --filter Reconnect", build], done: 4, now: "Build the release"))
            await cue("done")
            AppActivityController.shared.settle(
                sessionID: "demo-c1", reading: LiveActivityReading(detail: .finished, toolCount: 12, startedAt: begun), title: said("Flaky test"))
            AppActivityController.shared.workSettled(sessionID: "demo-c1", failed: false, length: Date().timeIntervalSince(begun))
        }

        /// What the card knows of the turn that asks: the edit it made, the commands since, the last of them still running.
        private func turn(_ commands: [String], done: Int, now current: String) -> LiveActivityBrief {
            let edit = LiveActivityStep(id: "edit", tool: "Edit", input: ["file_path": "/src/ReconnectScheduler.swift"], state: .done)
            let runs = commands.enumerated().map { n, command in
                LiveActivityStep(
                    id: "run-\(n)", tool: "Bash", input: ["command": command], state: n == commands.count - 1 ? .running : .done)
            }
            return LiveActivityBrief(
                steps: [edit] + runs, plan: LiveActivityPlan(done: done, total: 5, current: current, next: "Write the changelog"), files: 2,
                added: 18, removed: 6, beat: "000120310224123004213421", model: "claude-opus-4-5", fill: 0.47)
        }

        /// Three turns left running for the night, one finishing after another at the cues `1`, `2` and `3`. Between them
        /// `late` and `dawn` let the hours pass that the clock above them jumps over.
        private func night() async {
            let turns = [("demo-c1", said("Flaky test"), "Bash", 9), ("demo-c2", said("Feed cache"), "Edit", 21), ("demo-o2", said("Backups"), "Bash", 4)]
            var begun = Date().addingTimeInterval(-340)
            for (id, title, tool, count) in turns {
                await card(id, title, "studio")
                read(id, title, .tool, tool, count, since: begun, brief: CardSamples.working().state.brief)
            }
            await roll()
            for (n, turn) in turns.enumerated() {
                if let (hours, minutes) = [1: (4, 22), 2: (2, 48)][n] {
                    await cue(n == 1 ? "late" : "dawn")
                    begun.addTimeInterval(TimeInterval(-(hours * 60 + minutes) * 60))
                    for (id, title, tool, count) in turns[n...] {
                        read(id, title, .tool, tool, count + 9 * n, since: begun, brief: CardSamples.working().state.brief)
                    }
                }
                await cue("\(n + 1)")
                AppActivityController.shared.settle(
                    sessionID: turn.0, reading: LiveActivityReading(detail: .finished, toolCount: turn.3 + 14 + 40 * n, startedAt: begun), title: turn.1)
                AppActivityController.shared.workSettled(sessionID: turn.0, failed: false, length: Date().timeIntervalSince(begun))
            }
            await cue("end")
        }

        private func notice(_ title: String, _ wire: NoticeWire) {
            let content = UNMutableNotificationContent()
            NoticeContent.dress(content, as: wire, title: title)
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }

        private func said(_ english: String) -> String { FilmWords.said(english) }

        private func card(_ id: String, _ title: String, _ machine: String) async {
            AppActivityController.shared.start(sessionID: id, sessionTitle: title, serverName: machine)
            try? await Task.sleep(for: .milliseconds(700))
        }

        private func read(
            _ id: String, _ title: String, _ detail: LiveActivityDetail, _ tool: String, _ count: Int, since begun: Date,
            brief: LiveActivityBrief?
        ) {
            var brief = brief
            brief?.moved = Date().addingTimeInterval(LiveActivityQuiet.after * 2)
            AppActivityController.shared.update(
                sessionID: id, reading: LiveActivityReading(detail: detail, tool: tool, toolCount: count, startedAt: begun), title: title,
                brief: brief)
        }

        /// Waits for the script that films to drop `name`; the app may be behind the Lock Screen then.
        private func cue(_ name: String) async {
            guard let cues else { return }
            let task = UIApplication.shared.beginBackgroundTask(withName: "film-\(name)")
            let path = (cues as NSString).appendingPathComponent(name)
            while !FileManager.default.fileExists(atPath: path) { try? await Task.sleep(for: .milliseconds(60)) }
            UIApplication.shared.endBackgroundTask(task)
        }

        /// How far a photographed list of models is moved up, in points.
        private static let reach = ProcessInfo.processInfo.environment["TAILSCODE_FILM_REACH"].flatMap(Double.init).map { CGFloat($0) } ?? 160

        private func wait(_ seconds: Double) async { try? await Task.sleep(for: .milliseconds(Int(seconds * slowed * 1000))) }

        /// Slides the list inside `view` the way a slow thumb does, on the screen's own clock.
        private func glide(_ view: UIView?, by distance: CGFloat, seconds: Double) async {
            guard let list = view.flatMap(Self.list(in:)) else { return }
            let from = list.contentOffset.y
            let end = max(from, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
            let to = max(-list.adjustedContentInset.top, min(from + distance, end))
            let began = CACurrentMediaTime()
            let whole = MidgarFilmPace.stretched(seconds)
            while true {
                let part = min(1, (CACurrentMediaTime() - began) / whole)
                list.contentOffset.y = from + (to - from) * (0.5 - cos(part * .pi) / 2)
                if part >= 1 { return }
                await Self.nextFrame()
            }
        }

        private static func nextFrame() async {
            await withCheckedContinuation { done in
                var frame: NextFrame?
                frame = NextFrame {
                    done.resume()
                    frame = nil
                }
                _ = frame
            }
        }

        private static func list(in view: UIView) -> UIScrollView? {
            if let list = view as? UIScrollView, list.contentSize.height > list.bounds.height * 0.6, !(list is UITextView) { return list }
            for child in view.subviews { if let found = list(in: child) { return found } }
            return nil
        }

        private var cues: String? { ProcessInfo.processInfo.environment["TAILSCODE_CUE_DIR"] }

        /// Holds the scene, set, until the script that films it is recording, and goes on at the film's own pace.
        private func roll() async {
            pace(MidgarFilmPace.factor)
            mark("set")
            guard let cues else { return }
            let path = (cues as NSString).appendingPathComponent("roll")
            while !FileManager.default.fileExists(atPath: path) { try? await Task.sleep(for: .milliseconds(40)) }
        }

        /// Changes a dot too faint to be seen with every frame. The recorder writes a frame only when the screen has changed,
        /// and in a shell nothing does between two letters, so that a still could not be told from a stall.
        private func keepDrawing() {
            dot.backgroundColor = .white
            window.addSubview(dot)
            let link = CADisplayLink(target: self, selector: #selector(blink))
            link.preferredFrameRateRange = MidgarFrameRate.motion.range(on: window)
            link.add(to: .main, forMode: .common)
        }

        @objc private func blink() { dot.alpha = dot.alpha > 0.015 ? 0.01 : 0.02 }

        /// Leaves a file named after a moment, which holds the time it came.
        private func mark(_ name: String) {
            guard let cues else { return }
            let now = Data("\(Date().timeIntervalSince1970)".utf8)
            FileManager.default.createFile(atPath: (cues as NSString).appendingPathComponent(name), contents: now)
        }
    }
#endif
