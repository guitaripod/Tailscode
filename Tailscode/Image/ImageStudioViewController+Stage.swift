import TailscodeCore
import UIKit

/// What the stage is told, read off the desk.
extension ImageStudioViewController {
    func renderStage() {
        stage.apply(stageState())
        guard studio.arriving != nil else { return }
        if case .showing(let exhibit) = desk.stage, exhibit.id == studio.arriving {
            announceLanding(studio.caption(of: exhibit).words)
        }
        studio.settleArrival()
    }

    private func stageState() -> StudioStageState {
        remedies = []
        framedWords = hasWords
        if let refusal = desk.refusal { return refused(refusal) }
        switch desk.stage {
        case .empty: return desk.slot.references.first.map(drafting) ?? invitation()
        case .showing(let exhibit): return finished(exhibit)
        case .making(let job, _): return making(job)
        case .failed(let job, _): return failed(job)
        }
    }

    /// A picture, or until its own pixels are here the shelf's small one in its place.
    private func finished(_ exhibit: ImageGenExhibit) -> StudioStageState {
        var state = StudioStageState()
        let whole = studio.bitmap(for: exhibit)
        let image = whole ?? studio.small(for: exhibit)
        state.ratio = ratio(of: exhibit, drawn: image)
        guard let image else { return coming(exhibit, ratio: state.ratio) }
        let caption = studio.caption(of: exhibit)
        state.face = .finished
        state.picture = UIImage(cgImage: image)
        state.isOpenable = true
        state.caption = caption.words
        state.facts = caption.facts
        state.spoken = [caption.words, caption.facts].filter { !$0.isEmpty }.joined(separator: ", ")
        return state
    }

    /// A picture of the machine's that nothing here has a copy of: on its way, or not to be had.
    private func coming(_ exhibit: ImageGenExhibit, ratio: CGFloat) -> StudioStageState {
        var state = StudioStageState()
        state.ratio = ratio
        if studio.isUnreadable(exhibit) {
            state.face = .stopped
            state.tone = .attention
            state.sentence = ImageGenJobWords.notAnswering(machine: studio.endpoint.shortName)
        } else {
            state.face = .waiting
            state.activity = .working
            state.sentence = ImageGenJobWords.collecting
        }
        state.spoken = state.sentence
        return state
    }

    /// The picture the next render starts from, on a stage with nothing else to show.
    private func drafting(_ reference: ImageGenReference) -> StudioStageState {
        var state = StudioStageState()
        let image = drawn(reference)
        state.ratio = image.map(Self.ratio(of:)) ?? ratio(of: slot.aspect.pixels(slot.size))
        state.face = image == nil ? .waiting : .finished
        state.picture = image.map(UIImage.init(cgImage:))
        state.sentence = ImageGenWords.referenceHint(reference)
        state.caption = image == nil ? nil : state.sentence
        state.spoken = state.sentence
        return state
    }

    /// A render on its way: the machine's own sketch of it, or until there is one what is happening,
    /// over whatever it takes the place of.
    private func making(_ job: ImageGenJob) -> StudioStageState {
        var state = StudioStageState()
        let sketch = studio.sketch(of: job)
        state.ratio = ratio(of: job)
        state.face = sketch == nil ? .waiting : .painting
        state.sketch = sketch.map(UIImage.init(cgImage:))
        state.caption = job.ask.prompt
        state.sentence = job.line()
        state.activity = .working
        state.tone = .live
        state.bar = job.bar.map { [$0] } ?? []
        state.spoken = state.sentence
        if sketch == nil {
            state.picture = desk.underlay.flatMap(drawn).map(UIImage.init(cgImage:))
            state.dim = state.picture == nil ? 0 : 0.6
            state.note =
                state.picture == nil ? ImageGenSurface.dismissNote(painting: true) : desk.underNote
        } else {
            state.sketchCaption = ImageGenPreviewWords.caption
            switch job.progress?.stage {
            case .decoding, .saving: state.dim = 0.25
            default: break
            }
        }
        return state
    }

    /// One that did not arrive, over whatever was there before it.
    private func failed(_ job: ImageGenJob) -> StudioStageState {
        trouble(
            job.failure ?? job.line(), about: job.ask.prompt, offering: StudioRemedy.failed,
            over: desk.underlay.flatMap(drawn), ratio: ratio(of: job))
    }

    /// Nothing was sent, because the machine lacks what the engine needs.
    private func refused(_ reason: String) -> StudioStageState {
        let behind =
            desk.exhibit.flatMap { studio.bitmap(for: $0) ?? studio.small(for: $0) }
            ?? slot.references.first.flatMap(drawn)
        return trouble(
            reason, about: StudioWords.nothingSent,
            offering: StudioRemedy.refused(
                engine: studio.refused?.ask.engine ?? slot.engine, sighting: studio.sighting),
            over: behind, ratio: ratio(of: slot.aspect.pixels(slot.size)))
    }

    private func trouble(
        _ reason: String, about words: String, offering: [StudioRemedy], over picture: CGImage?,
        ratio: CGFloat
    ) -> StudioStageState {
        var state = StudioStageState()
        remedies = offering
        state.face = .failed
        state.tone = .danger
        state.sentence = reason
        state.caption = words
        state.remedies = offering.map(\.title)
        state.picture = picture.map(UIImage.init(cgImage:))
        state.ratio = picture.map(Self.ratio(of:)) ?? ratio
        state.dim = picture == nil ? 0 : 0.78
        state.spoken = [reason, words].filter { !$0.isEmpty }.joined(separator: ", ")
        return state
    }

    private func invitation() -> StudioStageState {
        var state = StudioStageState()
        state.face = .empty
        state.ratio = 0.7
        guard studio.door.isOpen || studio.isStaged else {
            state.emptyTitle = ImageGenEntryPoint.tooltip(configured: false)
            state.emptyBody = ImageGenWords.emptyBody
            state.remedies = [ForgeSetup.title]
            state.spoken = [state.emptyTitle, state.emptyBody].compactMap { $0 }.joined(separator: ", ")
            return state
        }
        if framedWords {
            state.isFramed = true
            state.ratio = ratio(of: slot.aspect.pixels(slot.size))
            state.emptyTitle = "\(slot.aspect.short) \(slot.aspect.ratioLabel)"
            state.emptyBody = [slot.applies(.size) ? slot.size.short : nil, studio.estimate(count: 1)]
                .compactMap { $0 }.joined(separator: " · ")
        } else {
            state.emptyTitle = library.isEmpty ? ImageGenWords.emptyTitle : ImageGenWords.stageEmptyKept
            state.emptyBody = library.isEmpty ? ImageGenWords.emptyBody : nil
            state.starters = ImageGenBrief.examples.prefix(4).map {
                StudioStarter(title: $0.title, detail: $0.detail, symbol: $0.symbol)
            }
        }
        state.behind = studio.newest.flatMap(studio.small(for:)).map(softened)
        state.behindLight = 0.34
        state.spoken = [state.emptyTitle, state.emptyBody].compactMap { $0 }.joined(separator: ", ")
        return state
    }

    /// The colours of the newest picture, worked out once for as long as it is the newest.
    private func softened(_ picture: CGImage) -> UIImage {
        if let glow, glow.source === picture { return glow.image }
        let image = StudioGlow.of(picture)
        glow = (picture, image)
        return image
    }
}

/// The shapes and pixels a state is made of.
extension ImageStudioViewController {
    private func drawn(_ underlay: ImageGenUnderlay) -> CGImage? {
        switch underlay {
        case .changing(let reference): return drawn(reference)
        case .previous(let exhibit): return studio.bitmap(for: exhibit) ?? studio.small(for: exhibit)
        }
    }

    private func drawn(_ reference: ImageGenReference) -> CGImage? {
        studio.bitmap(for: reference) ?? reference.kept.flatMap { studio.small(for: .kept($0)) }
    }

    private static func ratio(of image: CGImage) -> CGFloat {
        CGFloat(image.height) / CGFloat(max(image.width, 1))
    }

    private func ratio(of size: (width: Int, height: Int)) -> CGFloat {
        CGFloat(size.height) / CGFloat(max(size.width, 1))
    }

    private func ratio(of exhibit: ImageGenExhibit, drawn image: CGImage?) -> CGFloat {
        studio.shape(of: exhibit).map(ratio(of:)) ?? image.map(Self.ratio(of:)) ?? 1
    }

    /// The rectangle a render lands in, decided before it starts: the shape that was asked for, or
    /// the reference's own when it starts from one, because an edit takes its size from there.
    private func ratio(of job: ImageGenJob) -> CGFloat {
        guard let reference = job.ask.references.first else {
            return ratio(of: job.ask.aspect.pixels(job.ask.size))
        }
        if let item = reference.kept, let known = studio.shape(of: .kept(item)) { return ratio(of: known) }
        return drawn(reference).map(Self.ratio(of:)) ?? ratio(of: job.ask.aspect.pixels(job.ask.size))
    }

    private func announceLanding(_ words: String) {
        UIAccessibility.post(
            notification: .announcement,
            argument: NSAttributedString(
                string: StudioStageWords.landed(words: words),
                attributes: [.accessibilitySpeechQueueAnnouncement: true]))
    }
}

/// What a press on the stage does.
extension ImageStudioViewController {
    func remedyTapped(_ index: Int) {
        guard studio.door.isOpen || studio.isStaged else { return presentSetup() }
        guard remedies.indices.contains(index) else { return }
        Theme.Haptics.tap()
        switch remedies[index] {
        case .retry: desk.watched.map(studio.retry)
        case .putAway: desk.watched.map(studio.putAway)
        case .wake: studio.recheckMachine()
        case .useEngine(let engine): studio.sendRefused(with: engine)
        case .machine, .missing: presentMachine()
        case .reuse: break
        }
    }

    /// A starter is the first half of a sentence: its words land in the box and the shape it was
    /// written for is taken, and nothing is sent.
    func use(_ example: ImageGenBrief.Example) {
        Theme.Haptics.tap()
        studio.follow(aspect: example.aspect)
        if example.id == "cutout", slot.cutoutApplies { studio.setCutout(true) }
        studio.rememberDraft(example.prompt)
        takeWords()
        promptView.becomeFirstResponder()
    }

    /// Goes one along the shelf from what is on the stage.
    func walk(_ step: Int) {
        let entries = studio.entries
        guard
            let next = StudioShelf.step(
                from: StudioShelf.selection(in: entries, desk: desk), by: step, in: entries)
        else { return }
        pick(next)
    }

    func canWalk(_ step: Int) -> Bool {
        let entries = studio.entries
        let standing = StudioShelf.selection(in: entries, desk: desk)
        guard let standing, let next = StudioShelf.step(from: standing, by: step, in: entries) else {
            return false
        }
        return next != standing
    }

    /// Puts a tile on the stage, because the stage is directly beside it and the answer is the stage
    /// changing. Tapping the stage opens it full size, and nothing about choosing a picture decides
    /// what the next render is about: that is the reference verb's, pressed on purpose.
    func pick(_ id: String) {
        guard let entry = studio.entry(id) else { return }
        if let job = entry.job {
            studio.watch(job)
        } else if let exhibit = entry.exhibit {
            studio.show(exhibit)
        }
    }
}
