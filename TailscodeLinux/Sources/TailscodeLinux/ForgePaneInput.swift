import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension ForgePane {
    /// A key while this lane is the one in front, from one table with the pictures' lane, so a chord
    /// means the same beside a clip as beside a picture. While a clip plays and nobody types this is a
    /// player and answers a player's keys, except on a tile, whose arrows walk the shelf, and on a
    /// button, which Space presses. Esc takes the helper's paragraph away while that is up, and is
    /// otherwise the sheet's own way out.
    func take(_ chord: KeyChord, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        if chord.keyval == Keymap.escape {
            guard runner.draft != nil else { return false }
            runner.dismissRewrite()
            return true
        }
        let isTyping = Gtk.focusTakesText(window)
        if isPlaying, !isTyping, !shelf.hasFocus, let command = VideoCommand.command(for: chord),
            command != .playPause || !Gtk.focusIsButton(in: window)
        {
            if command == .change { showBoard() } else { drive(command) }
            return true
        }
        guard let command = ImageGenCommand.command(for: chord), !isTyping || command.worksWhileTyping
        else { return false }
        switch command {
        case .submit where isTyping:
            guard dock.hasFocus, !chord.shift else { return false }
        case .submit:
            guard chord.control || !Gtk.focusIsButton(in: window) else { return false }
        default: break
        }
        return handle(command)
    }

    /// Does what a chord asks for, or says it means nothing here: a clip has no engine, no cutout and
    /// no picture to copy, and a render that is out is not asked for a second time.
    private func handle(_ command: ImageGenCommand) -> Bool {
        switch command {
        case .submit:
            guard !board.isBusy else { return false }
            callPressed()
        case .stop:
            if board.isBusy {
                runner.stop()
            } else {
                guard runner.draft != nil else { return false }
                runner.dismissRewrite()
            }
        case .enhance: enhancePressed()
        case .size: sizeChip.open()
        case .seed: runner.pick(.seed, id: "reroll")
        case .reference: offerFrame()
        case .again:
            guard !board.isBusy, let entry = standing else { return false }
            again(entry)
        case .save:
            guard let entry = standing, entry.asset != nil else { return false }
            save(entry)
        case .editThis:
            guard !board.isBusy, let entry = standing, entry.asset != nil else { return false }
            continueFrom(entry)
        case .next: return step(by: 1)
        case .previous: return step(by: -1)
        case .submitSeveral, .several, .engine, .aspect, .detail, .cutout, .copy, .open: return false
        }
        return true
    }

    /// Walks the clips from the one on the stage. A render that made none is passed over: standing on
    /// it says why it failed, which is no answer to somebody looking for the next clip.
    private func step(by delta: Int) -> Bool {
        let clips = entries.filter(\.isPlayable)
        guard let next = clips.step(from: standing?.id, by: delta), next.id != standing?.id else {
            return false
        }
        play(next)
        shelf.reveal(next.id)
        return true
    }

    /// Stops this pane being drawn, and nothing else. It has to happen the instant the window is
    /// destroyed rather than a turn of the main loop later: the runner keeps yielding snapshots for
    /// as long as the render runs, and one that lands after the widgets are gone writes text into
    /// labels GTK has already freed.
    func stopDrawing() {
        runner.unwatch(self)
        runner.onNotice = nil
        if let rewriteObserver { NotificationCenter.default.removeObserver(rewriteObserver) }
        rewriteObserver = nil
        posters.onChange = nil
        openTask?.cancel()
        openTask = nil
    }

    /// The window is closing. The render is deliberately not touched — it lives in the runner, and
    /// a person who closed a window asked for the window to go, never for the other machine to stop
    /// — so what is let go of here is exactly what belongs to this view: the player, the sketch's
    /// texture, the posters and the lookup that would have fed the player.
    func shutdown() {
        stopDrawing()
        dropSketch()
        posters.release()
        if let held = referenceTexture, let raw = UnsafeMutableRawPointer(bitPattern: held.bits) {
            g_object_unref(raw)
        }
        referenceTexture = nil
        dock.tray.release()
        if let player {
            tailscode_mpv_free(player)
            HeapReturn.soon()
            self.player = nil
            surface = nil
        }
        if let callbackBox {
            Unmanaged<Box>.fromOpaque(callbackBox).release()
            self.callbackBox = nil
        }
    }

    /// Whether somebody is writing: the words, a chip's field or a line to the helper.
    private var isTyping: Bool { hostWindow.map(Gtk.focusTakesText) ?? false }

    func typed() {
        guard !typing else { return }
        if beforeEnhance != nil { beforeEnhance = nil }
        runner.describe(promptText)
    }

    func typedAvoid() {
        guard !typing else { return }
        guard let raw = gtk_editable_get_text(op(avoidEntry)) else { return }
        runner.avoid(String(cString: raw))
    }

    func typedSound() {
        guard !typing else { return }
        guard let raw = gtk_editable_get_text(op(soundEntry)) else { return }
        runner.hear(String(cString: raw))
    }

    /// What the button at the end of the words turned out to mean.
    func perform(_ action: ForgeAction) {
        switch action {
        case .render(let recipe):
            reason = nil
            releaseStage()
            runner.start(recipe)
        case .cancel:
            runner.stop()
        case .play(let asset):
            guard let entry = entry(for: asset) else { return }
            play(entry)
        case .edit, .choose:
            focusPrompt()
        case .configure:
            openSetup()
        case .checklist:
            openChecklist()
        }
    }

    /// Where the renderer lives, asked for the way a server is asked for: a surface that states
    /// this machine's own address, sweeps the tailnet for the box with the card, checks what it is
    /// given and explains what it finds. Every word of it is Core's.
    ///
    /// The renderer somebody picked is taken up by the runner rather than by this pane, because the
    /// setup window outlives the surface that opened it: closing the forge modal while the setup is
    /// still up must not be what decides whether the address they chose is ever pointed at.
    func openSetup() {
        ForgeSetupWindow.present(parent: hostWindow) { [weak self] in
            Gtk.onMain { [weak self] in
                ForgeRunner.shared.pointAtStoredRenderer()
                self?.reason = nil
            }
        }
    }

    /// What the machine can make, as the shared checklist for images and video led by video: the
    /// same one the server screen and the picture studio open. Finishing it is pressing Render,
    /// which is what the person came to do; changing the machine is the picker above, and it
    /// returns here.
    func openChecklist() {
        MediaChecklistFlow.open(
            endpoint: board.endpoint, focus: .video, parent: hostWindow,
            onFinish: { [weak self] in Gtk.onMain { [weak self] in self?.callPressed() } },
            onChanged: { [weak self] in Gtk.onMain { [weak self] in self?.reason = nil } })
    }

    /// Where the clip starts: a file chosen here, the end of a clip already made, or nothing. The
    /// same rows the start-from slot's own menu offers, so a keyboard and a pointer reach the same
    /// doors.
    func offerFrame() {
        slotView.open()
    }

    func frameRows() -> [(title: String, detail: String?, action: @Sendable () -> Void)] {
        var rows: [(title: String, detail: String?, action: @Sendable () -> Void)] = []
        rows.append(
            (ForgeWords.pickFileTitle, ForgeWords.pickFileHint,
             { [weak self] in Gtk.onMain { [weak self] in self?.pickFrameFile() } }))
        rows.append(
            (ImageGenReferenceSource.clipboard.title, nil,
             { [weak self] in Gtk.onMain { [weak self] in self?.pasteFrame() } }))
        for entry in board.history.filter({ board.canContinue($0) }).prefix(3) {
            rows.append(
                (ForgeWords.continueTitle(entry), ForgeWords.continueHint,
                 { [weak self] in
                     Gtk.onMain { [weak self] in
                         guard let self, let asset = entry.asset else { return }
                         self.runner.start(from: .clipEnd(asset))
                     }
                 }))
        }
        if board.recipe.frame != nil {
            rows.append(
                (ForgeWords.noFrameTitle, nil,
                 { [weak self] in Gtk.onMain { [weak self] in self?.runner.start(from: nil) } }))
        }
        return rows
    }

    func pickFrameFile() {
        Gtk.openFiles(parent: hostWindow) { [weak self] paths in
            guard let self, let path = paths.first else { return }
            Gtk.onMain { [weak self] in
                self?.runner.start(from: .file(path))
                self?.focusPrompt()
            }
        }
    }

    /// Ctrl+V in the words. Words are the text box's own to paste; a file or a picture is a start.
    func pasteIntoWords() -> Bool {
        guard Gtk.clipboardHoldsPicture else { return false }
        pasteFrame()
        return true
    }

    /// A picture on the clipboard is a start: files first, then a picture written once to a file the
    /// render can send.
    func pasteFrame() {
        Gtk.readClipboard { [weak self] offer in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                if let path = offer.paths.first(where: { ImageBytes.isPicture(named: $0) }) {
                    self.runner.start(from: .file(path))
                    return
                }
                guard let image = offer.images.first else {
                    return self.say(Localized.text("The clipboard holds no picture"))
                }
                guard
                    let path = ImageGenFiles.stage(image.data, named: "start.\(image.fileExtension)")
                else { return }
                self.runner.start(from: .file(path))
            }
        }
    }

    func entry(for asset: ForgeAsset) -> ForgeEntry? {
        entries.first { $0.asset == asset }
    }

    /// The clip the stage is on: the one asked for last, the one playing, or the one that landed.
    var standing: ForgeEntry? { lost ?? (chosen ?? playing ?? board.job.asset).flatMap(entry(for:)) }

    /// A tile was pressed. The render's own gives the stage back to it, a clip plays there, also while
    /// a render is out, and a render that made no clip says why.
    func choose(tile id: String) {
        if id == StudioShelf.inFlightID {
            releaseStage()
            return render()
        }
        guard let entry = entries.first(where: { $0.id == id }) else { return }
        if entry.asset != nil { return play(entry) }
        releaseStage()
        lost = entry
        reason = nil
        render()
    }

    /// Delete on a tile: a clip goes off the shelf, and the render that is out is stopped.
    func remove(tile id: String) {
        if id == StudioShelf.inFlightID { return runner.stop() }
        entries.first { $0.id == id }.map(takeOff)
    }

    /// A clip, asked for before it is opened. The file is on the machine that wrote it and `/view`
    /// answers one that has been cleaned up with a 404 — which a player reports in its own words,
    /// none of them about this machine — so Core is asked where the file is first and its sentence
    /// is what a clip that is gone says.
    ///
    /// The clip is the stage's from the moment it is asked for. The answer comes back later, and
    /// if the person has chosen something else, started a render or gone back to the board in the
    /// meantime, it is no longer the answer to anything.
    /// - Parameter takesKeys: whether the player may have the keyboard once it plays.
    func play(_ entry: ForgeEntry, takesKeys: Bool = true) {
        guard let asset = entry.asset, let client = runner.client(for: entry) else { return }
        AppLog.write(.ui, "forge play entry=\(entry.id) file=\(asset.filename) machine=\(client.endpoint.host)")
        guard tailscode_mpv_available() != 0 else {
            return refuse(Localized.text("This build has no libmpv, so a slot cannot play"))
        }
        if playing == asset, loaded, chosen == asset { return }
        playTicket += 1
        let ticket = playTicket
        chosen = asset
        lost = nil
        reason = nil
        working = Localized.text("Checking…")
        render()
        openTask?.cancel()
        openTask = Task { [weak self] in
            do {
                let url = try await client.locate(asset)
                Gtk.onMain { [weak self] in
                    guard let self, self.playTicket == ticket else { return }
                    self.open(asset, at: url, takesKeys: takesKeys)
                }
            } catch {
                let sentence = ForgeClient.reason(error, host: client.endpoint.host)
                Gtk.onMain { [weak self] in
                    guard let self, self.playTicket == ticket else { return }
                    self.refuse(sentence)
                }
            }
        }
    }

    /// The player, pointed at a file the machine has just confirmed it still has. The stage keeps
    /// the face it had until the player says the file is loaded, and only then crosses over. The
    /// player takes the keyboard for its own keys, but never out of the hands of somebody writing.
    private func open(_ asset: ForgeAsset, at url: URL, takesKeys: Bool) {
        working = nil
        guard ensurePlayer() else {
            return refuse(String(cString: tailscode_mpv_last_error()))
        }
        reason = nil
        playing = asset
        chosen = asset
        loaded = false
        tailscode_mpv_play(player, url.absoluteString)
        render()
        if takesKeys, !isTyping, let surface { gtk_widget_grab_focus(surface) }
    }

    /// Why a clip is not playing, in the sentence whoever refused it wrote — Core's for a file the
    /// machine no longer has, mpv's for one it will not decode. The stage stays up underneath it,
    /// because a reason with nothing to press is a dead end.
    func refuse(_ sentence: String) {
        playTicket += 1
        working = nil
        playing = nil
        chosen = nil
        loaded = false
        reason = sentence
        if player != nil { drive(["stop"]) }
        render()
    }

    /// Takes the stage off whatever it was on, and every answer still on its way back with it. A
    /// render starting, a clip about to be continued and a return to the board all begin here: the
    /// player is stopped, not merely hidden, because a clip left running under the sketch of the
    /// next one keeps its sound on and keeps the landed clip from ever being the one that plays.
    func releaseStage() {
        playTicket += 1
        openTask?.cancel()
        openTask = nil
        working = nil
        chosen = nil
        lost = nil
        guard playing != nil else { return }
        playing = nil
        loaded = false
        if player != nil { drive(["stop"]) }
    }

    /// Back to the stage with the clip stopped and the recipe that made it still in the boxes — the
    /// point of keeping a seed is that the next one is one edit away rather than a retype.
    func showBoard() {
        guard isPlaying || chosen != nil else { return }
        releaseStage()
        dropSketch()
        render()
        focusPrompt()
    }

    func drive(_ command: VideoCommand) {
        let arguments = command.mpvCommand
        guard !arguments.isEmpty else { return }
        drive(arguments)
    }

    func drive(_ arguments: [String]) {
        guard let player else { return }
        withCommand(arguments) { tailscode_mpv_command(player, $0) }
    }

    // MARK: drawing

    func render() {
        entries = board.history
        openOnArrival()
        refreshStage()
        refreshChips()
        refreshDock()
        refreshShelf()
        refreshMachine()
        onChange?()
    }

    /// How a render ended takes the stage, once, because that is what was waited for: a clip that
    /// landed plays, and one that failed says why, also over another clip being watched meanwhile.
    private func openOnArrival() {
        if standing != nil, runner.light == .failed { releaseStage() }
        guard let asset = runner.unpresented, let entry = entry(for: asset) else { return }
        runner.present(asset)
        announce(StudioStageWords.clipLanded(words: entry.recipe.prompt))
        play(entry)
    }

    /// The shape of what is on the stage. A render's is decided before it starts, by its recipe, so
    /// the sketch, the player and the held placeholder all sit in one rectangle; a clip being watched
    /// has its own.
    var ratio: Double {
        let watched = isPlaying ? playing.flatMap(entry(for:))?.recipe : nil
        let size = watched ?? (board.isBusy || board.job.isFinished ? board.job.recipe : board.recipe)
        return Double(size.width) / Double(max(size.height, 1))
    }

    /// One line that is not part of any state, said by whoever holds this lane.
    func say(_ line: String, remedy: StudioRemedy? = nil) { onNotice?(line, remedy) }

    /// Tells a screen reader what it cannot see happen.
    func announce(_ words: String) { tailscode_accessible_announce(root, words, 0) }
}
