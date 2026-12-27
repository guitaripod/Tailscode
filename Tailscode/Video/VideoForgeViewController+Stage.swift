import MidgarMediaUI
import TailscodeCore
import UIKit

extension VideoForgeViewController {
    private func stageState() -> MediaStageState {
        let job = board.job
        if job.isBusy { return making(job) }
        if let entry = stageEntry { return standing(entry) }
        return resting(job)
    }

    /// A render on its way.
    private func making(_ job: ForgeJob) -> MediaStageState {
        var state = MediaStageState()
        state.ratio = ratio(of: job.recipe)
        state.sketch = sketchImage
        state.face = sketchImage == nil ? .waiting : .painting
        state.render = renderName(of: job)
        let passes = lineFractions()
        state.progress = passes.isEmpty ? nil : passes.reduce(0, +) / Double(passes.count)
        state.step = passes.filter { $0 >= 1 }.count * 1000 + job.samplerStep
        state.isRipening = job.isCollecting
        state.caption = job.title
        state.sentence = [job.doing, job.clockLine()].compactMap { $0 }.joined(separator: " · ")
        state.spoken = state.sentence
        if sketchImage == nil { state.light = board.continuing.flatMap { picture(of: $0, endFrame: true) }?.cgImage }
        return state
    }

    /// What tells one render from the next for as long as it is watched: when it was asked for, which it knows
    /// before the machine has given it a name.
    private func renderName(of job: ForgeJob) -> String {
        "clip \(job.startedAt?.timeIntervalSince1970 ?? 0)"
    }

    private func ratio(of recipe: ForgeRecipe) -> CGFloat {
        CGFloat(recipe.size.height) / CGFloat(max(recipe.size.width, 1))
    }

    /// A clip, or until the renderer has said it is still there the wait for that. One that was just made is
    /// the last of its render until it is here, and then comes through on its first frame.
    private func standing(_ entry: ForgeEntry) -> MediaStageState {
        var state = MediaStageState()
        state.ratio = ratio(of: entry.recipe)
        state.subject = entry.id
        state.caption = entry.title
        guard entry.isPlayable else {
            state.face = .failed
            state.sentence = entry.failure
            state.spoken = [entry.failure, entry.title].compactMap { $0 }.joined(separator: ", ")
            return state
        }
        if stageClip != nil {
            state.face = .finished
            state.overlayVisible = true
            state.isOpenable = true
            state.arrival = arriving == entry.id ? entry.id : nil
            state.picture = firstFrame ?? picture(of: entry, endFrame: false)
            state.facts = entry.recipe.summary
            state.spoken = [entry.title, entry.recipe.summary].joined(separator: ", ")
        } else if let failure = stageFailure {
            state.face = .failed
            state.sentence = failure
            if !runner.isMissing(entry) { state.remedies = [String(localized: "Try again")] }
            state.spoken = [failure, entry.title].joined(separator: ", ")
        } else {
            state.sentence = Localized.text("Checking…")
            state.spoken = state.sentence
            state.face = .waiting
            if arriving == entry.id {
                state.face = sketchImage == nil ? .waiting : .painting
                state.sketch = sketchImage
                state.render = renderName(of: board.job)
                state.progress = 1
                state.isRipening = true
            } else {
                state.light = picture(of: entry, endFrame: false)?.cgImage
            }
        }
        return state
    }

    /// Nothing on the stage: how the last render ended where it made no clip, or what can be asked for.
    private func resting(_ job: ForgeJob) -> MediaStageState {
        var state = MediaStageState()
        state.ratio = ratio(of: board.recipe)
        switch job.phase {
        case .failed(let reason):
            state.face = .failed
            state.sentence = reason
            state.caption = job.recipe.prompt
            state.remedies = [failureRemedy()]
            state.spoken = [reason, job.recipe.prompt].filter { !$0.isEmpty }.joined(separator: ", ")
        case .cancelled:
            state.face = .stopped
            state.sentence = job.subtitle
            state.spoken = job.subtitle
        case .drafting, .submitting, .queued, .running, .done:
            state.face = .empty
            state.isFramed = !(promptView.text ?? "").trimmed().isEmpty
            state.emptyTitle = state.isFramed ? board.recipe.size.label : board.prompt
            state.emptyBody = state.isFramed ? board.value(of: .seconds) : ForgeBoard.notice
            state.spoken = [state.emptyTitle, state.emptyBody].compactMap { $0 }.joined(separator: ", ")
            state.light = board.history.first { $0.isPlayable }.flatMap { picture(of: $0, endFrame: false) }?.cgImage
            if runner.endpoint == nil {
                state.isFramed = false
                state.emptyTitle = ForgeEntryPoint.tooltip(configured: false)
                state.emptyBody = nil
                state.remedies = [ForgeSetup.title]
                state.spoken = state.emptyTitle
                state.light = openingPicture ?? state.light
            } else if let opening = board.recipe.frame, let picture = openingPicture {
                return opened(on: opening, picture)
            } else if let entry = board.continuing {
                state.emptyTitle = ForgeWords.continuingTitle(entry)
                state.emptyBody = ForgeWords.continuingBody
                state.remedies = [ForgeWords.continuingFreshTitle]
                state.isFramed = false
                state.light = picture(of: entry, endFrame: false)?.cgImage
                state.spoken = [state.emptyTitle, state.emptyBody].compactMap { $0 }.joined(separator: ", ")
            }
        }
        return state
    }

    /// The picture the next clip opens on, whole, with what to do about it.
    private func opened(on frame: ForgeFrame, _ picture: CGImage) -> MediaStageState {
        var state = MediaStageState()
        state.ratio = CGFloat(picture.height) / CGFloat(max(picture.width, 1))
        state.face = .finished
        state.subject = "opens \(frame)"
        state.picture = UIImage(cgImage: picture)
        state.caption = frame.detail
        state.facts = ForgeWords.openingBody
        state.spoken = [frame.detail, ForgeWords.openingBody].joined(separator: ". ")
        return state
    }

    /// The picture the next clip opens on, or nil while it is still being read or when it opens on none.
    private var openingPicture: CGImage? {
        openingReference.flatMap { reference in
            let studio = ImageStudio.shared
            return studio.bitmap(for: reference) ?? reference.kept.flatMap { studio.small(for: .kept($0)) }
        }
    }

    /// The picture of a clip that is already held, and one asked for when it is not: the first
    /// frame, or the last when a continuation is about to open on it. Asked for once per clip per
    /// screen, and the screen is redrawn only when something arrived, so a machine that cannot
    /// give one is not asked again on every frame the socket sends.
    func picture(of entry: ForgeEntry, endFrame: Bool) -> UIImage? {
        guard !runner.isMissing(entry), let asset = entry.asset,
            let endpoint = entry.endpoint ?? runner.endpoint, let url = asset.url(on: endpoint),
            let key = ClipPosters.key(entry, fallback: runner.endpoint)
        else { return nil }
        let wanted = endFrame ? ClipPosters.endKey(key) : key
        if let held = ClipPosters.cached(wanted) { return held }
        if framesAsked.insert(wanted).inserted {
            Task { [weak self] in
                let image =
                    endFrame
                    ? await ClipPosters.endFrame(of: url, key: key)
                    : await ClipPosters.poster(of: url, key: key)
                guard image != nil, let self else { return }
                self.updateStartFrom()
                self.renderStage()
            }
        }
        return endFrame ? ClipPosters.cached(key) : nil
    }

    private var jobFailed: Bool {
        if case .failed = board.job.phase { return true }
        return false
    }

    private func failureRemedy() -> String {
        if let reading = StudioMachineReading.forge(board), reading.cannotPaint {
            return Localized.text("See what is missing")
        }
        return String(localized: "Try again")
    }

    func remedyTapped() {
        guard runner.endpoint != nil else { return openRenderer() }
        if let entry = stageEntry, stageFailure != nil { return showOnStage(entry) }
        if board.continuing != nil, !runner.isRendering, !jobFailed {
            Theme.Haptics.selection()
            return runner.start(from: nil)
        }
        if let reading = StudioMachineReading.forge(board), reading.cannotPaint {
            return openChecklist()
        }
        renderTapped()
    }

    /// One press moves the board several times over (the helper is busy, the shape follows, the words
    /// change), so the screen is drawn once for all of them.
    @objc func boardDidChange() {
        guard !renderPending else { return }
        renderPending = true
        DispatchQueue.main.async { [weak self] in
            self?.renderPending = false
            self?.render(animated: true)
        }
    }

    func render(animated: Bool) {
        let rendering = runner.isRendering
        let landed = wasRendering && !rendering
        wasRendering = rendering
        adoptSketch()
        syncStage()
        renderStage()
        updateVerbs()
        applyStrip(animated: animated)
        updateChips()
        updateRenderButton()
        syncPrompt()
        updateEnhance()
        updateChrome()
        runClock()
        acknowledgeFailureIfShown()
        if landed, case .done = board.job.phase { announceLanding() }
    }

    /// The render broke and the card saying why is on the stage in front of the person, so the way
    /// in to video can stop wearing it. A surface that is built but not yet on screen has shown
    /// nobody anything, and a failure that belongs to a clip's file is not the render's.
    func acknowledgeFailureIfShown() {
        guard jobFailed, stageEntry == nil, view.window != nil else { return }
        runner.acknowledgeFailure()
    }

    func renderStage() {
        let state = stageState()
        framedWords = state.isFramed
        stage.apply(state)
        if stageClip == nil { player.clear() } else { arriving = nil }
    }

    /// Has an empty stage take the shape of the clip the words would make, or let go of it, once the box has
    /// words or has none.
    func frameWords() {
        let hasWords = !(promptView.text ?? "").trimmed().isEmpty
        guard hasWords != framedWords, stage.state.face == .empty else { return }
        renderStage()
    }

    /// The machine's sketch, decoded away from the main thread and only if it is still the newest
    /// when it is ready. A render that sends none leaves the stage on the phase's own face.
    private func adoptSketch() {
        let job = board.job
        guard job.isBusy else {
            if stageClip != nil || job.isFinished { decoding?.cancel() }
            return
        }
        guard let frame = job.sketch, frame != sketchFrame else { return }
        sketchFrame = frame
        decoding?.cancel()
        decoding = Task { [weak self] in
            let image = await Task.detached { StudioSketch.decode(frame) }.value
            guard let self, !Task.isCancelled, self.sketchFrame == frame, let image else { return }
            self.sketchImage = image
            self.renderStage()
            var snapshot = self.stripSource.snapshot()
            if snapshot.indexOfItem(.job) != nil {
                snapshot.reconfigureItems([.job])
                self.stripSource.apply(snapshot, animatingDifferences: false, completion: nil)
            }
        }
    }

    /// Which clip is on the stage: the one a render just delivered, the first time this screen
    /// sees it, until somebody puts another there; nothing while a render is out, because the
    /// render is what the stage is for. A clip is presented once however many times the screen is
    /// opened, and one that landed while the screen was closed is presented the first time it shows.
    private func syncStage() {
        let job = board.job
        if job.isBusy {
            if stageEntry != nil || stageClip != nil || locating != nil { releaseStage() }
            if case .submitting = job.phase, sketchImage != nil, sketchFrame == nil || job.sketch == nil {
                sketchImage = nil
                sketchFrame = nil
            }
            return
        }
        guard let asset = runner.unpresented,
            let entry = board.history.first(where: { $0.asset == asset })
        else { return }
        runner.present(asset)
        putOnStage(entry, arrives: stage.state.isWorking)
    }

    /// Takes the stage off whatever it was on, and every answer still on its way back with it: the
    /// player is cleared, not merely hidden, because a clip left running under the sketch of the
    /// next one keeps its sound on.
    func releaseStage() {
        stageTicket += 1
        locating?.cancel()
        locating = nil
        revealed = nil
        stageEntry = nil
        stageClip = nil
        stageFailure = nil
        arriving = nil
        firstFrame = nil
        player.clear()
    }

    func showOnStage(_ entry: ForgeEntry) {
        putOnStage(entry)
        renderStage()
        updateVerbs()
        applyStrip(animated: false)
    }

    /// A clip is the stage's from the moment it is asked for. The renderer is asked whether the
    /// file is still there, and the answer is believed only while the clip it was asked about is
    /// still the one on the stage.
    private func putOnStage(_ entry: ForgeEntry, arrives: Bool = false) {
        releaseStage()
        stageEntry = entry
        arriving = arrives ? entry.id : nil
        guard entry.isPlayable else { return }
        let ticket = stageTicket
        let runner = runner
        locating = Task { [weak self] in
            let located: Result<URL, Error>
            do {
                let url = try await runner.locate(entry)
                if arrives { await self?.bringFirstFrame(of: url, ticket: ticket) }
                located = .success(url)
            } catch {
                located = .failure(error)
            }
            guard let self, !Task.isCancelled, self.stageTicket == ticket, let asset = entry.asset
            else { return }
            switch located {
            case .success(let url):
                self.stageClip = (asset, url)
                self.player.show(url)
                self.player.setMuted(self.muted)
            case .failure(let error):
                let host = (entry.endpoint ?? self.runner.endpoint)?.host ?? ""
                self.stageFailure = ForgeClient.reason(error, host: host)
            }
            self.locating = nil
            self.renderStage()
            self.updateVerbs()
            self.applyStrip(animated: false)
        }
    }

    /// Fetches the frame a new clip comes through on, at the stage's own size, and gives up on it soon: a
    /// clip that is here is worth more than a better look at its arrival.
    private func bringFirstFrame(of url: URL, ticket: Int) async {
        let frame = await ClipPosters.opening(of: url)
        guard stageTicket == ticket else { return }
        firstFrame = frame
    }

    /// One second is the whole resolution a wait like this needs, and the clock stops the moment
    /// the render does.
    private func runClock() {
        guard runner.isRendering else {
            clock?.cancel()
            clock = nil
            return
        }
        guard clock == nil else { return }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.renderStage()
            }
        }
    }
}
