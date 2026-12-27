import AppKit
import TailscodeCore

/// What a clip can be asked to do, from the capsule under the stage, a key or a right click on its
/// tile.
extension VideoLane {
    func tileMenu(for item: StudioShelfItem) -> [[StudioMenuRow]] {
        guard let entry = entry(item.id) else {
            return item.isJob ? [[row(.stop) { [weak self] in self?.runner.stop() }]] : []
        }
        let up = StudioMenuRow(
            id: "stage", title: ImageGenAction.stage.title, symbol: ImageGenAction.stage.symbol
        ) { [weak self] in self?.select(tile: entry.id) }
        let away = row(StudioStageVerb(.discard), on: entry)
        let staging = board.isBusy ? [] : [up]
        guard entry.isPlayable, !runner.isMissing(entry) else {
            return [staging + [row(reuseVerb, on: entry)], [away]]
        }
        let offered = StudioVideoVerbs.offered(
            state: .done, hasWords: entry.recipe.isRenderable && !board.isBusy, playing: false,
            isHistory: false, canContinue: board.canContinue(entry)
        ).filter { $0.id != "play" }
        return [staging, offered.map { row($0, on: entry) }, [away]].filter { !$0.isEmpty }
    }

    /// A clip pressed while another renders. The stage is the render's until it ends, so the clip opens
    /// in the viewer over it, and one with nothing to play says why.
    func look(at entry: ForgeEntry) {
        guard case .unavailable(let reason)? = clipSource(for: entry) else { return open(entry) }
        say(
            reason,
            offer: StudioOffer(title: StudioRemedy.reuse.title) { [weak self] in self?.reuse(entry) })
    }

    func shelfMenu() -> [[StudioMenuRow]] { [] }

    private func row(_ verb: StudioStageVerb, on entry: ForgeEntry) -> StudioMenuRow {
        row(verb) { [weak self] in self?.perform(verb.id, on: entry) }
    }

    private func row(_ verb: StudioStageVerb, _ act: @escaping @MainActor () -> Void) -> StudioMenuRow {
        StudioMenuRow(verb, perform: act)
    }

    private var reuseVerb: StudioStageVerb {
        StudioStageVerb(
            id: "reuse", title: StudioRemedy.reuse.title, hint: ForgeWords.frameHint,
            symbol: "arrow.uturn.backward")
    }

    func open(tile id: String) { entry(id).map(open) }

    #if DEBUG
        /// What the stage's Open full size does, for a headless run that has no hand to press the verb.
        func openFullSize() { exhibit.map(open) }
    #endif

    func performOnStage(_ verb: StudioStageVerb) { performOnStage(verb.id) }

    func performOnStage(_ id: String) { exhibit.map { perform(id, on: $0) } }

    private func perform(_ id: String, on entry: ForgeEntry) {
        switch id {
        case "play":
            if entry.id != exhibit?.id { select(tile: entry.id) }
            videoStage.togglePlayback()
        case "save": save(entry)
        case "share": share(entry)
        case "copy": copy(entry)
        case "open": open(entry)
        case "again": again(entry)
        case "continue": continueFrom(entry)
        case "frame": chooseFrame(of: entry)
        case "discard": takeOff(entry)
        case "reuse": reuse(entry)
        default: break
        }
    }

    /// The same words again with a fresh seed — the one thing a person wants after a clip that was
    /// nearly right.
    private func again(_ entry: ForgeEntry) {
        guard !board.isBusy else { return }
        runner.reuse(entry)
        runner.pick(.seed, id: "reroll")
        videoDock.take(brief: board.recipe.prompt)
        brief.submit(prompt: board.recipe.prompt)
    }

    /// The next clip opens where this one ended: the clip is put on the stage first, wherever Continue
    /// it was pressed from, and the stage says what it is now waiting for — the clip's poster held
    /// dimmed behind a card that names it — while the words come back to be edited into what happens
    /// next and the caret goes to them. With a render out the stage stays that render's, and only the
    /// brief changes. A clip on another machine cannot be continued from here, and the line says which
    /// machine has it.
    private func continueFrom(_ entry: ForgeEntry) {
        guard entry.isPlayable else { return }
        guard board.canContinue(entry) else {
            say(ForgeWords.continueElsewhere(entry.endpoint?.shortName ?? host))
            return
        }
        videoStage.pausePlayback()
        stageEntryID = entry.id
        continuedID = entry.id
        runner.extend(entry)
        MacHaptics.shared.play(.selection)
        say(ForgeWords.continuingNotice(entry))
        videoDock.take(brief: board.recipe.prompt)
    }

    /// Opens the clip over the Studio, standing still, for one of its frames to be edited or set moving.
    private func chooseFrame(of entry: ForgeEntry) {
        videoStage.pausePlayback()
        if !StudioClipFiles.holds(entry) { say(Localized.text("Fetching…")) }
        Task { [weak self] in
            guard let self, let file = await self.localCopy(of: entry) else { return }
            StudioCourier.chooseFrame(of: file, named: entry.title, in: self.videoStage.window) {
                [weak self] in self?.say($0)
            }
        }
    }

    func reuse(_ entry: ForgeEntry) {
        runner.reuse(entry)
        videoDock.take(brief: entry.recipe.prompt)
    }

    /// Takes a clip off the shelf, with the stage turning to the one beside it, and leaves the same two
    /// ways to have it back a picture has: the button in the line that says so, and the Edit menu's Undo.
    private func takeOff(_ entry: ForgeEntry) {
        let wasOnStage = stageEntryID == entry.id
        if wasOnStage {
            videoStage.pausePlayback()
            stageEntryID = board.history.neighbour(of: entry.id)?.id
            continuedID = nil
        }
        runner.takeOff(entry)
        let back: @MainActor () -> Void = { [weak self, runner] in
            runner.putBack(entry)
            if wasOnStage, let self, !self.board.isBusy { self.select(tile: entry.id) }
        }
        say(ForgeWords.removedNotice, offer: StudioOffer(title: ImageGenWords.undoTitle, perform: back))
        guard let undo = videoStage.window?.undoManager else { return }
        undo.registerUndo(withTarget: runner) { _ in MainThread.call(back) }
        undo.setActionName(ImageGenAction.discard.title)
    }

    /// The clip as a file on this Mac, for a save, a drag, the share sheet and the pasteboard, which
    /// take files and not bytes. It comes once from the machine that wrote it.
    func localCopy(of entry: ForgeEntry) async -> URL? {
        guard let client = runner.client(for: entry) else { return nil }
        do {
            return try await StudioClipFiles.file(of: entry, from: client.endpoint)
        } catch {
            say(ForgeClient.reason(error, host: client.endpoint.host))
            return nil
        }
    }

    /// A clip into a file of the person's choosing. A clip is minutes of video over a tailnet, so the
    /// press is answered at once with what is happening, and a second press on the same clip while it
    /// is coming is not a second download.
    private func save(_ entry: ForgeEntry) {
        guard saving.insert(entry.id).inserted else { return }
        if !StudioClipFiles.holds(entry) { say(Localized.text("Fetching…")) }
        Task { [weak self] in
            guard let self else { return }
            let file = await self.localCopy(of: entry)
            self.saving.remove(entry.id)
            guard let file else { return }
            StudioFiles.save(file: file, name: entry.fileName, window: self.videoStage.window) {
                [weak self] line, offer in self?.say(line, offer: offer)
            }
        }
    }

    private func share(_ entry: ForgeEntry, from anchor: NSView? = nil) {
        Task { [weak self] in
            guard let self, let url = await self.localCopy(of: entry) else { return }
            StudioFiles.share(url, from: anchor ?? self.videoStage)
        }
    }

    private func copy(_ entry: ForgeEntry) {
        Task { [weak self] in
            guard let self, let url = await self.localCopy(of: entry) else { return }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([url as NSURL])
            self.say(Localized.text("Clip copied"))
        }
    }

    /// Open full size: the clip in the viewer's sheet, stacked on the Studio, with the system's own
    /// controls — the Studio's stage keeps its room, and a second look at a clip is not a reason to
    /// give up the first.
    private func open(_ entry: ForgeEntry) {
        guard entry.asset != nil, opening != entry.id else { return }
        opening = entry.id
        videoStage.pausePlayback()
        Task { [weak self] in
            guard let self else { return }
            do {
                let url = try await self.runner.locate(entry)
                guard self.opening == entry.id else { return }
                self.opening = nil
                MediaViewer.shared.play(
                    clip: url, title: entry.title, host: self.videoStage.window,
                    save: { [weak self] _ in self?.save(entry) },
                    share: { [weak self] anchor in self?.share(entry, from: anchor) },
                    playback: ClipPlayback(
                        loops: MediaLoop.loops(duration: Double(entry.recipe.seconds))))
            } catch {
                guard self.opening == entry.id else { return }
                self.opening = nil
                self.say(ForgeClient.reason(error, host: self.host))
            }
        }
    }
}
