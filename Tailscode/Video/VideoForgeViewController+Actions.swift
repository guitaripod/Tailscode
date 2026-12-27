import TailscodeCore
import UIKit

extension VideoForgeViewController {
    /// One control, two meanings, and it says which it is: a render out is stopped from the same
    /// place it was started. A renderer that was never set up, or has something missing, gets the
    /// setup instead of a render, and a clip waiting to be continued says that is what the press
    /// will do.
    func updateRenderButton() {
        let rendering = runner.isRendering
        let isUnset = !rendering && (runner.endpoint == nil || board.blocker != nil)
        let continuing = !rendering && !isUnset && board.continuing != nil
        let words =
            rendering
            ? ImageGenWords.stopTitle
            : (isUnset
                ? Localized.text("Set up")
                : (continuing ? ForgeWords.extendTitle : Localized.text("Render")))
        renderButton.say(
            words,
            symbol: rendering ? "stop.fill" : (continuing ? "forward.end.fill" : ForgeEntryPoint.symbol),
            spoken: isUnset
                ? (runner.endpoint == nil ? ForgeSetup.title : Localized.text("See what is missing")) : nil,
            isReady: rendering || canSend)
    }

    /// Whether a press sends something or opens the setup. Without either it asks for the words.
    var canSend: Bool {
        runner.endpoint == nil || board.blocker != nil || !(promptView.text ?? "").trimmed().isEmpty
    }

    func renderTapped() {
        guard !runner.isRendering else {
            runner.stop()
            return
        }
        guard runner.endpoint != nil else { return openRenderer() }
        guard board.blocker == nil else { return openChecklist() }
        guard board.recipe.isRenderable else {
            promptView.becomeFirstResponder()
            return
        }
        if repeatsKeptClip { runner.pick(.seed, id: "reroll") }
        startRender(board.recipe)
    }

    /// Whether pressing Render would ask for a clip the shelf already holds, word for word and
    /// seed for seed: the same seed on the same words makes the same clip, a few minutes of the
    /// machine's card spent on a copy. Never so for settings taken back on purpose — reusing a
    /// clip's seed is how the same clip is asked for again.
    private var repeatsKeptClip: Bool {
        !seedReused && board.history.contains { $0.isPlayable && $0.recipe == board.recipe }
    }

    private func startRender(_ recipe: ForgeRecipe) {
        rack.setOpen(false)
        view.endEditing(true)
        holdFocus()
        sketchImage = nil
        sketchFrame = nil
        beforeEnhance = nil
        seedReused = false
        releaseStage()
        runner.render(recipe)
    }

    /// The clip beside the one on the stage, or the newest when none is.
    func walk(_ step: Int) {
        let clips = board.history
        let next = clips.firstIndex { $0.id == stageEntry?.id }.map { $0 + step } ?? 0
        guard clips.indices.contains(next) else { return }
        Theme.Haptics.selection()
        showOnStage(clips[next])
    }

    /// Closes the topmost thing: the card with the words written out, then the words, then the screen.
    /// What is rendering goes on.
    func escape() {
        if let enhanceOverlay { return enhanceOverlay.requestDismiss() }
        guard promptView.isFirstResponder else {
            return rack.isOpen ? rack.setOpen(false) : dismiss(animated: true)
        }
        promptView.resignFirstResponder()
        holdFocus()
        setNeedsFocusUpdate()
    }

    /// What the machine can make, as the shared checklist for images and video led by video: the same
    /// one the picture studio and the server screen open. Finishing it is pressing Render.
    func openChecklist() {
        Theme.Haptics.tap()
        MediaSetupGate.present(
            focus: .video, from: self, onFinish: { [weak self] in self?.renderTapped() },
            onChanged: { [weak self] in self?.render(animated: false) })
    }

    func openRenderer() {
        Theme.Haptics.tap()
        let nav = UINavigationController(rootViewController: ForgeSetupViewController())
        nav.navigationBar.prefersLargeTitles = true
        present(nav, animated: true)
    }

    func toggleSound() {
        muted.toggle()
        Theme.Haptics.selection()
        player.setMuted(muted)
        updateVerbs()
    }

    private func loops(_ entry: ForgeEntry) -> Bool {
        MediaLoop.loops(duration: Double(entry.recipe.seconds))
    }

    /// Opens the clip at the size of the phone. The inline loop is paused underneath for as long as
    /// the system player is up and resumed when it leaves, so a clip that was unmuted is never
    /// heard twice.
    func openStageClip() {
        guard let clip = stageClip, let entry = stageEntry else { return }
        Theme.Haptics.tap()
        player.setPlaying(false)
        ClipTheatre.present(clip.url, loops: loops(entry), from: self) { [weak self] in
            guard let self, self.stageClip?.url == clip.url else { return }
            self.player.setPlaying(true)
        }
    }

    /// Shows a kept clip while a render is out. The stage belongs to the render then, so the clip
    /// opens in the system player over it and the render carries on underneath.
    func peek(_ entry: ForgeEntry) {
        guard entry.isPlayable else {
            if let failure = entry.failure { notice(failure) }
            return
        }
        guard peeking == nil else { return }
        let runner = runner
        peeking = Task { [weak self] in
            let located: Result<URL, Error>
            do {
                located = .success(try await runner.locate(entry))
            } catch {
                located = .failure(error)
            }
            guard let self else { return }
            self.peeking = nil
            switch located {
            case .success(let url):
                guard self.view.window != nil else { return }
                Theme.Haptics.tap()
                ClipTheatre.present(url, loops: self.loops(entry), from: self)
            case .failure(let error):
                Theme.Haptics.error()
                self.notice(
                    ForgeClient.reason(
                        error, host: (entry.endpoint ?? runner.endpoint)?.host ?? ""))
            }
        }
    }

    func share(_ entry: ForgeEntry) {
        fetch(entry, to: "share") { [weak self] file in
            guard let self, self.isUp else { return }
            ClipExport.share(file, from: self, source: self.verbs)
        }
    }

    /// Saving on a phone means the photo library, which is where a clip a person made goes. It goes there
    /// whether or not this screen is still up when the file has come.
    func save(_ entry: ForgeEntry) {
        fetch(entry, to: "save") { [weak self] file in
            switch await NamedMediaExport.saveVideoToPhotos(file) {
            case .saved:
                Theme.Haptics.success()
                Self.say(String(localized: "Saved to Photos"), on: self)
            case .denied:
                Theme.Haptics.warning()
                Self.say(String(localized: "Allow photo access in Settings to save videos."), on: self)
            case .failed:
                Theme.Haptics.error()
                Self.say(String(localized: "Couldn't save to Photos"), on: self)
            }
        }
    }

    /// The clip as a file on this device, said to be on its way only when it is, and said again to a second
    /// press for the same thing. Both that and what is then done with it go on after the person leaves the
    /// app, for as long as the system lets them.
    private func fetch(
        _ entry: ForgeEntry, to errand: String, then use: @escaping @MainActor (URL) async -> Void
    ) {
        let errand = errand + entry.id
        guard fetching.insert(errand).inserted else {
            Theme.Haptics.warning()
            return notice(Localized.text("Fetching…"))
        }
        if !StudioClipFiles.holds(entry) { notice(Localized.text("Fetching…")) }
        let runner = runner
        let hold = BackgroundTaskLockGuard(application: .shared).holdAwake(reason: "VideoForge.fetch")
        Task { [weak self] in
            defer { hold?.release() }
            let file: Result<URL, Error>
            do {
                file = .success(try await runner.export(entry))
            } catch {
                file = .failure(error)
            }
            switch file {
            case .success(let url):
                await use(url)
            case .failure(let error):
                Theme.Haptics.error()
                Self.say(
                    ForgeClient.reason(error, host: (entry.endpoint ?? runner.endpoint)?.host ?? ""),
                    on: self)
            }
            self?.fetching.remove(errand)
        }
    }

    /// Starts the next clip where this one ended, and says so: the keyboard is put away first so
    /// the box can take the clip's words, the player is stopped, and the stage, the button and the
    /// start-from slot all name the clip that is being continued. Then the box is focused, because
    /// the words are what changes. A clip that is gone, or that lives on another machine than the
    /// one rendering now, is said to be, rather than started from.
    func continueIt(_ entry: ForgeEntry) {
        guard !runner.isRendering else { return }
        guard !runner.isMissing(entry), board.canContinue(entry) else {
            Theme.Haptics.warning()
            if runner.isMissing(entry) {
                notice(ForgeFailure.missingFile((entry.endpoint ?? runner.endpoint)?.host ?? "").description)
            } else {
                notice(ForgeWords.continueElsewhere(entry.endpoint?.shortName ?? ""))
            }
            return
        }
        Theme.Haptics.selection()
        view.endEditing(true)
        releaseStage()
        beforeEnhance = nil
        runner.extend(entry)
        setPrompt(board.recipe.prompt)
        notice(ForgeWords.continuingNotice(entry))
        promptView.becomeFirstResponder()
    }

    /// Holds a clip still where the stage had got to, or at its start, so a frame of it can be chosen to
    /// edit or to open the next clip on.
    func chooseFrame(of entry: ForgeEntry) {
        let isHere = stageEntry?.id == entry.id && stageClip != nil
        let reached = isHere ? player.seconds : nil
        if isHere { player.setPlaying(false) }
        let runner = runner
        Task { [weak self] in
            do {
                let url = try await runner.locate(entry)
                guard let self, self.isUp else { return }
                StudioCourier.chooseFrame(of: url, named: entry.title, at: reached, over: self)
            } catch {
                Theme.Haptics.error()
                Self.say(
                    ForgeClient.reason(error, host: (entry.endpoint ?? runner.endpoint)?.host ?? ""), on: self)
            }
        }
    }

    func reuse(_ entry: ForgeEntry) {
        Theme.Haptics.selection()
        view.endEditing(true)
        seedReused = true
        beforeEnhance = nil
        runner.reuse(entry)
        setPrompt(board.recipe.prompt)
    }

    /// Takes a clip off the shelf, with the stage turning to the one beside it, and leaves the same two
    /// ways to have it back a picture has: the button in the line that says so, and the system's own undo.
    func takeOff(_ entry: ForgeEntry) {
        Theme.Haptics.tap()
        let wasOnStage = stageEntry?.id == entry.id
        let beside = wasOnStage ? board.history.neighbour(of: entry.id) : nil
        if wasOnStage { releaseStage() }
        runner.takeOff(entry)
        if let beside { showOnStage(beside) }
        let back: @MainActor () -> Void = { [weak self, runner] in
            runner.putBack(entry)
            if wasOnStage, !runner.isRendering { self?.showOnStage(entry) }
        }
        notice(ForgeWords.removedNotice, offer: StudioOffer(title: ImageGenWords.undoTitle, perform: back))
        guard let undo = undoManager else { return }
        undo.registerUndo(withTarget: runner) { _ in MainThread.call(back) }
        undo.setActionName(ImageGenAction.discard.title)
    }

    #if DEBUG
        /// Opens the renderer's own screen when asked, and sets a first frame or raises the rewrite
        /// card, so every part of this surface can be photographed without a finger driving it.
        func scrollForVerification() {
            EnhanceBench.runIfRequested(on: self)
            let environment = ProcessInfo.processInfo.environment
            let opening = environment["TAILSCODE_VIDEO_OPEN"]
            if opening == "renderer" || opening == "sweep" || opening == "check" {
                openRenderer()
            }
            if environment["TAILSCODE_VIDEO_FRAME"] != nil {
                runner.start(from: ForgeRunner.stagedPicture())
            }
            walk("TAILSCODE_VIDEO_STEPS") { [weak self] step in
                switch step {
                case "sound": self?.toggleSound()
                case "gallery": if let rack = self?.rack { rack.setOpen(!rack.isOpen) }
                case "large": self?.openStageClip()
                case "back": self?.presentedViewController?.dismiss(animated: true)
                default: break
                }
            }
            if environment["TAILSCODE_VIDEO_CARD"] != nil {
                let words = (promptView.text ?? "").trimmed()
                presentEnhanceOverlay(original: words)
                enhanceOverlay?.render(
                    .ready([
                        EnhancedPrompt(
                            id: 0, label: "qwen3-8b",
                            text:
                                "A slow push-in on a ginger cat asleep on warm terracotta roof tiles in late afternoon light, its flank rising and falling as a soft breeze stirs the fur at its ears. Dust motes drift through the golden air above a skyline of chimneys. Distant rooftop doves coo and a faint church bell rings once.",
                            aspect: nil)
                    ]), original: words)
            }
        }
    #endif
}
