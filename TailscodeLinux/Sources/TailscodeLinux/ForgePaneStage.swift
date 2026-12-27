import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension ForgePane {
    /// Everything the stage says, from what the board and the player hold right now.
    func refreshStage() {
        let job = board.job
        if !isPlaying || loaded { gtk_aspect_frame_set_ratio(op(frame), Float(ratio)) }
        if let frame = job.sketch, frame != shownSketch { adoptSketch(frame) }
        switch job.phase {
        case .drafting, .failed, .cancelled: if !isPlaying { dropSketch() }
        default: break
        }

        var sentence: String?
        var detail: String?
        var tone: ActivityTone?
        var breathing = false
        var card: StudioStageCard?
        var verbs: [StudioVerb] = []
        var showVerbs = false
        var spoken = ForgeBoard().prompt

        if let aside = reason {
            sentence = aside
            tone = .danger
        } else if let waiting = working {
            sentence = waiting
            tone = .live
            breathing = true
        }

        if let lost {
            showFace("empty")
            gtk_widget_set_visible(emptyColumn, 0)
            refreshBackdrop(asset: entries.first(where: \.isPlayable)?.asset, dim: 0.3)
            card = lostCard(lost)
            tone = tone ?? .danger
            spoken = lost.detail
        } else if board.isBusy, !isPlaying {
            showFace("picture")
            if sentence == nil {
                sentence = busyLine(job)
                tone = .live
                breathing = true
            }
            spoken = busyLine(job)
            if sketchTexture != 0 {
                gtk_stack_set_visible_child_name(op(art), "sketch")
            } else {
                showHeld(key: "working", bits: 0, opacity: 1)
            }
            verbs = reservedVerbs
        } else if case .failed(let why) = job.phase, !isPlaying {
            showFace("empty")
            gtk_widget_set_visible(emptyColumn, 0)
            refreshBackdrop(asset: entries.first(where: \.isPlayable)?.asset, dim: 0.3)
            card = failureCard(why)
            runner.acknowledgeFailure()
            tone = tone ?? .danger
            spoken = why
        } else if isPlaying {
            showFace("picture")
            if loaded { showPlayer() }
            if let entry = playing.flatMap(entry(for:)) {
                if sentence == nil {
                    sentence = entry.title
                    detail = entry.detail
                }
                verbs = clipVerbs(for: entry)
                showVerbs = loaded
                spoken = entry.title
            }
        } else if let entry = continuation(), !isLocating {
            showFace("empty")
            gtk_widget_set_visible(emptyColumn, 0)
            refreshBackdrop(asset: entry.asset, dim: 0.34)
            card = continuationCard(entry)
            if case .cancelled = job.phase, sentence == nil {
                sentence = ImageGenWords.stoppedNotice
                tone = .attention
            }
            spoken = ForgeWords.continuingTitle(entry)
        } else if let opening, opening.bits != 0, !isLocating {
            showHeld(key: "opens " + opening.reference.id, bits: opening.bits, opacity: 1)
            if case .cancelled = job.phase, sentence == nil {
                sentence = ImageGenWords.stoppedNotice
                tone = .attention
            } else if sentence == nil {
                sentence = board.recipe.frame?.detail
                detail = ForgeWords.openingBody
            }
            spoken = [board.recipe.frame?.detail ?? "", ForgeWords.openingBody].joined(separator: ". ")
        } else if let asset = job.asset, let entry = entries.first(where: { $0.asset == asset }) {
            showFace("picture")
            let key = ForgePosters.key(for: asset)
            showHeld(key: key, bits: posters.textures[key] ?? 0, opacity: 1)
            if sentence == nil {
                sentence = entry.title
                detail = entry.detail
            }
            verbs = clipVerbs(for: entry)
            showVerbs = true
            spoken = entry.title
        } else {
            showFace("empty")
            gtk_widget_set_visible(emptyColumn, 1)
            refreshBackdrop(asset: entries.first(where: \.isPlayable)?.asset, dim: 0.16)
            if sentence == nil, case .cancelled = job.phase {
                sentence = ImageGenWords.stoppedNotice
                tone = .attention
            }
            if sentence == nil, let line = board.readiness.flatMap(MediaReading.videoLine) {
                sentence = line.detail
                tone = line.tone
                breathing = line.state == .working
            }
            if sentence == nil, backdropKey != nil, let name = board.endpoint?.shortName {
                sentence = StudioWords.heldFromShelf(machine: name)
            }
        }
        shell.setState(sentence, detail: detail, tone: tone, breathing: breathing)
        shell.setProgress(isPlaying || lost != nil ? nil : progressSegments(job))
        shell.setVerbs(verbs, visible: showVerbs)
        shell.setCard(card)
        shell.describe(spoken)
    }

    /// A picture held in the frame while nothing is playing and nothing is painting: a landed
    /// clip's poster, or an empty placeholder in the clip's own shape until there is one.
    func showHeld(key: String, bits: UInt, opacity: Double) {
        showFace("picture")
        if heldKey != key {
            Gtk.removeChildren(of: heldSlot)
            if bits != 0, let picture = Gtk.studioPicture(bits: bits) {
                Gtk.setHidden(picture, true)
                gtk_box_append(ptr(heldSlot), picture)
            } else {
                let placeholder = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
                Gtk.addClass(placeholder, "draw-working")
                gtk_widget_set_hexpand(placeholder, 1)
                gtk_widget_set_vexpand(placeholder, 1)
                gtk_box_append(ptr(heldSlot), placeholder)
            }
            heldKey = key
        }
        gtk_widget_set_opacity(heldSlot, opacity)
        gtk_stack_set_transition_type(op(art), GTK_STACK_TRANSITION_TYPE_NONE)
        gtk_stack_set_visible_child_name(op(art), "held")
    }

    func showFace(_ name: String) {
        gtk_stack_set_visible_child_name(op(faces), name)
    }

    /// The sentence for a render in flight, in the order a person watches it: which pass and step, or
    /// what it is waiting on before there are any, and how much longer.
    func busyLine(_ job: ForgeJob) -> String {
        [job.doing, job.clockLine()].compactMap { $0 }.joined(separator: " · ")
    }

    /// The progress line, one segment per pass when the machine says which node is working and the
    /// one bar it has otherwise — and nothing at all until there is a count to draw it from.
    func progressSegments(_ job: ForgeJob) -> [Double]? {
        guard job.isBusy, let fraction = job.fraction else { return nil }
        if let passes = StudioProgress.passes(
            running: job.census?.running, step: job.samplerStep, steps: job.samplerSteps)
        {
            return passes
        }
        return [fraction]
    }

    /// A clip's poster, held dimmed behind everything the empty stage says: the newest clip's by
    /// default, and the clip a continuation opens on while one is waiting to be written.
    func refreshBackdrop(asset: ForgeAsset?, dim: Double) {
        let key = asset.map(ForgePosters.key(for:))
        let bits = key.flatMap { posters.textures[$0] } ?? 0
        guard bits != 0, let key else {
            if backdropKey != nil {
                Gtk.removeChildren(of: backdrop)
                backdropKey = nil
            }
            return
        }
        if backdropKey != key {
            Gtk.removeChildren(of: backdrop)
            if let picture = Gtk.studioPicture(bits: bits, fit: GTK_CONTENT_FIT_COVER) {
                Gtk.setHidden(picture, true)
                gtk_box_append(ptr(backdrop), picture)
            }
            backdropKey = key
        }
        gtk_widget_set_opacity(backdrop, dim)
    }

    /// The finished clip's verbs: a copy somewhere of the person's own, another take of it, and the
    /// next clip from where this one ended. They hold their room while a render is out, and offer only
    /// the copy then: one clip is made at a time. Each verb acts on the clip the stage is on when it is
    /// pressed: the stage looks the action up then, not when the button was drawn.
    func clipVerbs(for entry: ForgeEntry) -> [StudioVerb] {
        guard entry.asset != nil else { return [] }
        let pane = Weak(self)
        var verbs = [
            StudioVerb(
                id: ImageGenAction.save.rawValue, glyph: ImageGenAction.save.glyph,
                title: ImageGenAction.save.title,
                hint: Localized.text("Write the clip somewhere of your own"), key: ImageGenCommand.save.key,
                perform: { pane.value?.save(entry) })
        ]
        guard !board.isBusy else { return verbs }
        verbs.append(
            StudioVerb(
                id: ImageGenAction.again.rawValue, glyph: ImageGenAction.again.glyph,
                title: ImageGenAction.again.title,
                hint: ImageGenAction.again.hint, key: ImageGenCommand.again.key,
                perform: { pane.value?.again(entry) }))
        if board.canContinue(entry) {
            verbs.append(
                StudioVerb(
                    id: "extend", glyph: "⏭", title: ForgeWords.extendTitle,
                    hint: ForgeWords.extendHint, isPrimary: true, key: ImageGenCommand.editThis.key,
                    perform: { pane.value?.continueFrom(entry) }))
        }
        verbs.append(
            StudioVerb(
                id: StudioErrand.frame.rawValue, glyph: StudioErrand.frame.glyph,
                title: ForgeWords.frameTitle, hint: StudioErrand.frame.hint,
                perform: { pane.value?.chooseFrame(of: entry) }))
        return verbs
    }

    /// The same buttons with nothing behind them, for the room they take while a render is out.
    private var reservedVerbs: [StudioVerb] {
        [
            (ImageGenAction.save.rawValue, ImageGenAction.save.glyph, ImageGenAction.save.title),
            (ImageGenAction.again.rawValue, ImageGenAction.again.glyph, ImageGenAction.again.title),
            ("extend", "⏭", ForgeWords.extendTitle),
            (StudioErrand.frame.rawValue, StudioErrand.frame.glyph, ForgeWords.frameTitle),
        ].map { StudioVerb(id: $0.0, glyph: $0.1, title: $0.2, hint: "", perform: {}) }
    }

    /// Another take of a clip: its own words and settings, with a fresh seed.
    func again(_ entry: ForgeEntry) {
        guard !board.isBusy else { return }
        runner.reuse(entry)
        runner.pick(.seed, id: "reroll")
        callPressed()
    }

    /// Takes a clip off the shelf, and the stage to the one beside it when it was on that one. Its file
    /// stays on the machine that wrote it, so the line that says so can have it back.
    func takeOff(_ entry: ForgeEntry) {
        let stood = standing?.id == entry.id
        let beside = stood && !board.isBusy ? entries.neighbour(of: entry.id) : nil
        if stood { releaseStage() }
        runner.takeOff(entry)
        if let beside, beside.asset != nil { play(beside, takesKeys: false) }
        let pane = Weak(self)
        let runner = runner
        say(
            ForgeWords.removedNotice,
            remedy: StudioRemedy(title: ImageGenWords.undoTitle) {
                runner.putBack(entry)
                if stood, let pane = pane.value, !pane.board.isBusy { pane.choose(tile: entry.id) }
            })
    }

    /// The next clip opens where this one ended. The stage lets go of the clip and says what it is
    /// now waiting for — a card naming the clip, its poster behind it, the words in the box to be
    /// changed into what happens next — so the press has an answer on screen rather than a slot
    /// that changed beside the prompt.
    func continueFrom(_ entry: ForgeEntry) {
        guard !board.isBusy else { return }
        guard board.canContinue(entry) else {
            return say(ForgeWords.continueElsewhere(entry.endpoint?.shortName ?? ""))
        }
        AppLog.write(.ui, "forge continue entry=\(entry.id) file=\(entry.asset?.filename ?? "-")")
        releaseStage()
        dropSketch()
        reason = nil
        runner.extend(entry)
        render()
        focusPrompt()
    }

    /// The stage let go of for a picture the next clip is to open on.
    func clearForOpening() {
        reason = nil
        guard !board.isBusy else { return }
        releaseStage()
        dropSketch()
    }

    /// Opens a clip where a frame of it can be chosen, held still at the moment the stage had reached.
    func chooseFrame(of entry: ForgeEntry) {
        guard let asset = entry.asset, let client = runner.client(for: entry) else { return }
        var reached: Double?
        if playing == asset, let player {
            drive(["set", "pause", "yes"])
            reached = max(0, tailscode_mpv_number(player, "time-pos"))
        }
        let pane = Weak(self)
        Task { [weak self, reached] in
            do {
                let url = try await client.locate(asset)
                Gtk.onMain {
                    ClipSheet.present(
                        name: entry.title, source: url.absoluteString,
                        duration: TimeInterval(entry.recipe.seconds), playhead: "clip|" + entry.id, at: reached,
                        isChoosing: true, failed: {},
                        notice: { text in Gtk.onMain { pane.value?.say(text) } })
                }
            } catch {
                let sentence = ForgeClient.reason(error, host: client.endpoint.host)
                Gtk.onMain { [weak self] in self?.say(sentence) }
            }
        }
    }

    var isLocating: Bool { chosen != nil && !isPlaying }

    /// The clip the next render would open on the end of, while the stage has nothing else to say.
    func continuation() -> ForgeEntry? {
        guard !board.isBusy, board.job.asset == nil, let entry = board.continuing else { return nil }
        return entry
    }

    func continuationCard(_ entry: ForgeEntry) -> StudioStageCard {
        let pane = Weak(self)
        return StudioStageCard(
            subject: entry.id, sentence: ForgeWords.continuingTitle(entry),
            note: ForgeWords.continuingBody, mark: "⏭",
            remedies: [
                (title: ForgeWords.continuingFreshTitle, primary: false,
                 perform: { pane.value?.runner.start(from: nil) })
            ])
    }

    /// The clip's bytes, fetched from the machine that wrote them, into a file of the person's
    /// choosing — never a re-encode of what the player showed. The name offered says what the clip
    /// is rather than where the machine happened to file it.
    func save(_ entry: ForgeEntry) {
        guard let asset = entry.asset, let client = runner.client(for: entry),
            saving.insert(entry.id).inserted
        else { return }
        AppLog.write(.ui, "forge save entry=\(entry.id) file=\(asset.filename) as=\(entry.fileName) machine=\(client.endpoint.host)")
        say(Localized.text("Fetching…"))
        Task { [weak self] in
            do {
                let data = try await client.fetch(asset)
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.saving.remove(entry.id)
                    Gtk.saveFile(parent: self.hostWindow, suggestedName: entry.fileName, data: data) { [weak self] path in
                        guard let path else { return }
                        Gtk.onMain { [weak self] in self?.say(ImageGenWords.savedNotice(path: path)) }
                    }
                }
            } catch {
                let sentence = ForgeClient.reason(error, host: client.endpoint.host)
                Gtk.onMain { [weak self] in
                    self?.saving.remove(entry.id)
                    self?.say(sentence)
                }
            }
        }
    }

    /// The failure's one honest sentence and the remedies that follow from it: the same words
    /// again, the machine's own account, and another look.
    private func failureCard(_ why: String) -> StudioStageCard {
        let pane = Weak(self)
        return StudioStageCard(
            subject: board.job.handle ?? "", sentence: why,
            remedies: [
                (title: ImageGenJobWords.tryAgain, primary: true,
                 perform: { pane.value?.callPressed() }),
                (title: ImageGenMachineWords.title + "…", primary: false,
                 perform: { pane.value?.machine.open() }),
                (title: ImageGenMachineWords.checkAgain, primary: false,
                 perform: { pane.value?.runner.probe() }),
            ])
    }

    /// Why a render on the shelf made no clip, with its words and settings still there to be used.
    private func lostCard(_ entry: ForgeEntry) -> StudioStageCard {
        let pane = Weak(self)
        return StudioStageCard(
            subject: entry.id, sentence: entry.detail, note: entry.title,
            remedies: [
                (title: ForgeWords.reuseTitle, primary: true, perform: { pane.value?.reuse(entry) }),
                (title: ImageGenAction.discard.title, primary: false,
                 perform: { pane.value?.takeOff(entry) }),
            ])
    }

    /// A clip's words and settings back in the brief. A stage that was only saying why there is no clip
    /// has nothing more to say.
    func reuse(_ entry: ForgeEntry) {
        if lost != nil { releaseStage() }
        runner.reuse(entry)
        focusPrompt()
    }
}
