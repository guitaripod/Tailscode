import CGtkShim
import Foundation
import TailscodeCore

/// Every decision the next render is made of.
extension ImageStudio {
    func advance(_ field: ImageGenField) {
        revise {
            $0.slot.advance(field)
            if field == .engine { $0.forgetRefusal() }
        }
        if field == .aspect { aspectChosen = true }
        rememberChoices()
    }

    /// Sets one decision outright rather than walking to it, which is what a menu row means.
    func choose(engine: ImageGenEngine) {
        revise {
            $0.slot.setEngine(engine)
            $0.forgetRefusal()
        }
        rememberChoices()
    }

    func choose(aspect: ImageGenAspect) {
        revise { $0.slot.setAspect(aspect) }
        aspectChosen = true
        rememberChoices()
    }

    /// The shape the helper answered with: followed, but never counted as a choice by hand.
    func follow(aspect: ImageGenAspect) {
        guard aspect != slot.aspect else { return }
        revise { $0.slot.setAspect(aspect) }
        rememberChoices()
    }

    func choose(size: ImageGenSize) {
        revise { $0.slot.setSize(size) }
        rememberChoices()
    }

    func choose(detail: ImageGenDetail) {
        revise { $0.slot.setDetail(detail) }
        rememberChoices()
    }

    func setNegative(_ words: String) {
        guard words != slot.negative else { return }
        revise(brief: true) { $0.slot.setNegative(words) }
    }

    func setCutout(_ on: Bool) { revise(brief: true) { $0.slot.setCutout(on) } }

    /// Holds the number the picture on the stage was painted from, or lets the next render roll one
    /// again. Holding is how a person changes one word and sees only that word change.
    func toggleSeedHold() {
        let facts = desk.exhibit.flatMap(facts(of:))
        revise(brief: true) { $0.toggleSeed(facts: facts) }
    }

    /// Adds one more picture for the next render to work from, up to what the encoder holds.
    func attach(_ reference: ImageGenReference) {
        var outcome = ImageGenDesk.Start.held
        revise(brief: true) { outcome = $0.attach(reference) }
        if let line = outcome.notice { say(line) }
    }

    /// Takes in a picture brought from elsewhere in the app, with the stage cleared for it.
    func bring(_ reference: ImageGenReference) {
        var outcome = ImageGenDesk.Start.held
        revise(brief: true) { outcome = $0.bring(reference) }
        if let line = outcome.notice { say(line) }
    }

    /// Lets go of one, by its name or by the path it is held at.
    func detach(_ name: String) { revise(brief: true) { $0.slot.release(name) } }

    /// Makes a picture what the next render starts from.
    func start(from exhibit: ImageGenExhibit) {
        var outcome = ImageGenDesk.Start.held
        let path = localPath(of: exhibit)
        let facts = facts(of: exhibit)
        revise(brief: true) { outcome = $0.start(from: exhibit, localPath: path, facts: facts) }
        if let line = outcome.notice { say(line) }
    }

    /// Clears the stage and the brief. The pictures stay on the shelf and the renders go on.
    func startOver() { revise(brief: true) { $0.startOver() } }
}

/// Asking for pictures, and taking the asking back.
extension ImageStudio {
    /// The one thing to try on a first picture, or nil on every other.
    func firstChange(of exhibit: ImageGenExhibit) -> FirstPictureChange? {
        FirstPictureSteps.change(for: exhibit.id, words: caption(of: exhibit))
    }

    /// Asks for it in one press. The picture stays what the next words are about, so they can go on from there.
    func make(_ change: FirstPictureChange, of exhibit: ImageGenExhibit) {
        let words = caption(of: exhibit)
        revise(brief: true) { $0.write(change, over: words) }
        if !desk.isHeld(exhibit) { start(from: exhibit) }
        submit(change.prompt)
    }

    /// Asks for what the brief says: once, or as several from different numbers.
    func submit(_ words: String, count: Int = 1) {
        let ask = desk.ask(words)
        guard ask.hasWords else { return }
        send(ask, seeds: desk.seeds(count))
    }

    /// Asks for a picture again as it was asked for the first time (its own words, shape, size and
    /// starting pictures, whatever the chips say by now) from fresh numbers.
    func again(_ exhibit: ImageGenExhibit, count: Int = 1) {
        withAsk(behind: exhibit) { [weak self] ask in self?.again(ask, count: count) }
    }

    /// The same for one that is not a picture yet, or never became one.
    func again(_ ask: ImageGenAsk, count: Int = 1) {
        send(ask, seeds: ImageGenDesk.freshSeeds(count))
    }

    /// Puts what a picture was asked for with back in the brief, to be changed.
    func recall(_ exhibit: ImageGenExhibit, then: @escaping @Sendable () -> Void) {
        withAsk(behind: exhibit) { [weak self] ask in
            self?.recall(ask)
            then()
        }
    }

    func recall(_ ask: ImageGenAsk) {
        revise(brief: true) { $0.recall(ask) }
        aspectChosen = true
        rememberChoices()
    }

    /// Hands over what a picture was asked for with. One the machine kept may not have been read
    /// yet, in which case its file is asked first.
    private func withAsk(
        behind exhibit: ImageGenExhibit, _ then: @escaping @Sendable (ImageGenAsk) -> Void
    ) {
        if let ask = desk.ask(behind: exhibit, facts: facts(of: exhibit)) { return then(ask) }
        guard case .kept(let item) = exhibit, library.facts[item.id] == nil else {
            return say(ImageGenLibraryWords.noWords)
        }
        library.describe(item) { [weak self] facts in
            guard let self else { return }
            guard let facts else {
                return self.say(ImageGenJobWords.notAnswering(machine: self.endpoint.shortName))
            }
            guard let ask = self.desk.ask(behind: exhibit, facts: facts) else {
                return self.say(ImageGenLibraryWords.noWords)
            }
            then(ask)
        }
    }

    /// Joins the line, unless the machine is known not to have what this engine needs: a render that
    /// could only fail is refused here, where the words still are, rather than there.
    private func send(_ ask: ImageGenAsk, seeds: [UInt64]) {
        if let seen = sighting, seen.reachable, !seen.available(ask.engine) {
            refused = (ask, seeds)
            revise {
                $0.refuse(
                    ImageGenWords.cannotRender(
                        engine: ask.engine, machine: endpoint.shortName,
                        missing: seen.missing(for: ask.engine)))
            }
            return
        }
        refused = nil
        FirstPictureSteps.asked()
        let ahead = desk.out.count
        let jobs = ImageGenQueue.shared.ask(ask, seeds: seeds, on: endpoint, owner: owner)
        revise { $0.sent(jobs) }
        if let first = jobs.first, desk.watching != first.id || MediaViewer.current != nil {
            say(ImageGenJobWords.queued(ahead: ahead))
        }
    }

    /// Sends what was refused after all, painted by an engine the machine does have.
    func sendRefused(with engine: ImageGenEngine) {
        guard var held = refused else { return }
        held.ask.engine = engine
        send(held.ask, seeds: held.seeds)
    }

    /// Takes back the render a stop with no other address means: the one on the stage, else the one
    /// being painted.
    func stop() {
        guard let job = desk.stoppable else { return }
        stop(job)
    }

    func stop(_ job: ImageGenJob) { ImageGenQueue.shared.stop(job.id) }

    func stopAll() { ImageGenQueue.shared.stopAll(of: owner) }

    func retry(_ job: ImageGenJob) {
        revise { $0.watch(job.id) }
        ImageGenQueue.shared.retry(job.id)
    }

    func putAway(_ job: ImageGenJob) { ImageGenQueue.shared.putAway(job.id) }

    func watch(_ job: ImageGenJob) { revise { $0.watch(job.id) } }

    /// Puts a picture on the stage. One of the machine's own is read and brought as it goes up.
    func show(_ exhibit: ImageGenExhibit) {
        pictures.forgive(exhibit.id)
        if case .kept(let item) = exhibit { library.describe(item) }
        revise { $0.show(exhibit) }
    }

    /// Takes a picture off the shelf here, or puts it back.
    func hide(_ exhibit: ImageGenExhibit) {
        let wasOnStage = desk.exhibit?.id == exhibit.id
        let beside = StudioShelf.neighbour(
            of: exhibit.id, in: StudioShelf.merge(desk: desk, machine: library.items))
        if wasOnStage, case .kept(let item) = beside { library.describe(item) }
        reviseHidden { $0.hide(exhibit, revealing: beside) }
        say(
            ImageGenLibraryWords.hiddenNotice,
            remedy: StudioRemedy(title: ImageGenWords.undoTitle) { [weak self] in
                Gtk.onMain { [weak self] in
                    self?.unhide(exhibit)
                    if wasOnStage { self?.show(exhibit) }
                }
            })
    }

    func unhide(_ exhibit: ImageGenExhibit) { reviseHidden { $0.unhide(exhibit) } }

    /// Changes what is hidden and writes it down, reading first what another surface may have hidden
    /// since, and lets the others read it back.
    private func reviseHidden(_ change: (inout ImageGenDesk) -> Void) {
        revise {
            $0.readHidden()
            change(&$0)
            $0.keepHidden()
        }
        for other in others { other.revise { $0.readHidden() } }
    }

    func showHidden(_ shown: Bool) { revise { $0.showHidden(shown) } }
}

/// The pictures themselves: what is known about each, and its bytes when somebody needs them.
extension ImageStudio {
    func facts(of exhibit: ImageGenExhibit) -> ImageGenLibraryFacts? {
        guard case .kept(let item) = exhibit else { return nil }
        return library.facts[item.id]
    }

    func caption(of exhibit: ImageGenExhibit) -> String {
        switch exhibit {
        case .made(let picture): return picture.prompt
        case .kept(let item): return ImageGenFacts.caption(for: library.facts[item.id])
        }
    }

    func factsLine(of exhibit: ImageGenExhibit) -> String {
        switch exhibit {
        case .made(let picture): return ImageGenFacts.line(for: picture)
        case .kept(let item): return ImageGenFacts.line(for: library.facts[item.id])
        }
    }

    /// A picture's own size, where it is known without opening it.
    func shape(of exhibit: ImageGenExhibit) -> (width: Int, height: Int)? {
        let width: Int?
        let height: Int?
        switch exhibit {
        case .made(let picture): (width, height) = (picture.width, picture.height)
        case .kept(let item):
            let known = library.facts[item.id]
            (width, height) = (known?.width, known?.height)
        }
        guard let width, let height, width > 0, height > 0 else { return nil }
        return (width, height)
    }

    /// Whether a picture can be asked for again. One nobody has read yet may turn out to have no
    /// words, which is said when it is asked rather than guessed before.
    func hasWords(_ exhibit: ImageGenExhibit) -> Bool {
        if exhibit.isKept, facts(of: exhibit) == nil { return true }
        return desk.ask(behind: exhibit, facts: facts(of: exhibit)) != nil
    }

    func fileName(of exhibit: ImageGenExhibit) -> String {
        switch exhibit {
        case .made(let picture): return ImageGenFacts.fileName(for: picture)
        case .kept(let item):
            return ImageGenFacts.fileName(for: item, facts: library.facts[item.id])
        }
    }

    /// Where this device holds a picture's own bytes, or nil until they have been brought.
    func localPath(of exhibit: ImageGenExhibit) -> String? {
        if case .made(let picture) = exhibit, FileManager.default.fileExists(atPath: picture.path) {
            return picture.path
        }
        return exhibit.item.flatMap(library.localOriginal)
    }

    /// Hands over the file a verb works on, bringing it first when only the machine has it.
    func withFile(of exhibit: ImageGenExhibit, _ then: @escaping @Sendable (String) -> Void) {
        if let path = localPath(of: exhibit) { return then(path) }
        let machine = endpoint.shortName
        guard let item = exhibit.item else { return say(ImageGenJobWords.fileGone(machine: machine)) }
        say(ImageGenJobWords.collecting)
        let library = self.library
        Task.detached { [weak self] in
            let result = await library.bringOriginal(item)
            Gtk.onMain { [weak self] in
                guard let self else { return }
                switch result {
                case .success:
                    if let path = library.localOriginal(item) { then(path) }
                case .failure(.refused):
                    self.say(ImageGenJobWords.fileGone(machine: machine))
                case .failure:
                    self.say(ImageGenJobWords.notAnswering(machine: machine))
                }
            }
        }
    }

    /// A picture's pixels, or zero while they are being brought, which asking for them starts.
    func bits(for exhibit: ImageGenExhibit) -> UInt {
        bits(exhibit.id, path: localPath(of: exhibit), item: exhibit.item)
    }

    /// The same for one the next render starts from.
    func bits(for reference: ImageGenReference) -> UInt {
        bits(reference.id, path: reference.path, item: reference.kept)
    }

    private func bits(_ id: String, path: String?, item: ImageGenLibraryItem?) -> UInt {
        let held = pictures.bits(id)
        if held == 0 { pictures.bring(id, from: source(path: path, item: item)) }
        return held
    }

    /// The same for somebody who cannot go on without them.
    func withBits(of exhibit: ImageGenExhibit, _ then: @escaping @Sendable (UInt) -> Void) {
        let held = pictures.bits(exhibit.id)
        guard held == 0 else { return then(held) }
        pictures.bring(
            exhibit.id, from: source(path: localPath(of: exhibit), item: exhibit.item), then: then)
    }

    private func source(path: String?, item: ImageGenLibraryItem?) -> @Sendable () async -> Data? {
        let library = self.library
        return {
            if let path, !path.isEmpty, let data = FileManager.default.contents(atPath: path) {
                return data
            }
            guard let item else { return nil }
            return await library.fetchOriginal(item)
        }
    }

    /// A small stand-in for a picture whose own pixels are still coming: the shelf's thumbnail.
    func smallBits(for exhibit: ImageGenExhibit) -> UInt {
        exhibit.libraryID.flatMap { library.textures[$0] } ?? 0
    }

    /// The picture at a path this studio knows, so one dragged from its own shelf or stage is
    /// started from where the machine keeps it rather than sent back there.
    func exhibit(atPath path: String) -> ImageGenExhibit? {
        if let made = slot.pictures.first(where: { $0.path == path }) { return .made(made) }
        return library.item(atPath: path).map(ImageGenExhibit.kept)
    }
}
