import Foundation
import MidgarCore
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

    func choose(size: ImageGenSize) {
        revise { $0.slot.setSize(size) }
        rememberChoices()
    }

    func choose(detail: ImageGenDetail) {
        revise { $0.slot.setDetail(detail) }
        rememberChoices()
    }

    /// The shape the helper answered with: followed, but never counted as a choice by hand.
    func follow(aspect: ImageGenAspect) {
        guard aspect != slot.aspect, slot.applies(.aspect) else { return }
        revise { $0.slot.setAspect(aspect) }
        rememberChoices()
    }

    func rememberChoices() {
        guard !isStaged else { return }
        ImageGenStore.remember(cloud: slot.cloud)
        ImageGenStore.remember(device: slot.paintsOnDevice)
        ImageGenStore.remember(engine: slot.engine, aspect: slot.aspect)
        ImageGenStore.remember(size: slot.size, detail: slot.detail)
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

    /// Whether there is a number to hold.
    var canHoldSeed: Bool {
        guard slot.seedApplies else { return false }
        return slot.seed.isHeld || desk.seedToHold(facts: desk.exhibit.flatMap(facts(of:))) != nil
    }

    /// Adds one more picture for the next render to work from, up to what the encoder holds.
    func attach(_ reference: ImageGenReference) {
        var outcome = ImageGenDesk.Start.held
        revise(brief: true) { outcome = $0.attach(reference) }
        if let line = outcome.notice { say(line) }
    }

    /// Takes in a picture brought from elsewhere in the app: it is held for the next one to be painted
    /// from and has the stage to itself, unless a render being watched is on it.
    func bring(_ reference: ImageGenReference) {
        var outcome = ImageGenDesk.Start.held
        revise(brief: true) { outcome = $0.bring(reference) }
        if let line = outcome.notice { say(line) }
    }

    /// Puts another picture in the place of one that is held: the words address them by their place.
    func replace(_ reference: ImageGenReference, with other: ImageGenReference) {
        guard let index = slot.references.firstIndex(where: { $0.isSame(as: reference) }) else {
            return attach(other)
        }
        revise(brief: true) { $0.slot.references[index] = other }
    }

    /// Lets go of one, by its name or by the path it is held at.
    func detach(_ name: String) { revise(brief: true) { $0.slot.release(name) } }

    func detachAll() { revise(brief: true) { $0.slot.releaseAllReferences() } }

    /// Makes a picture what the next render starts from.
    func start(from exhibit: ImageGenExhibit) {
        var outcome = ImageGenDesk.Start.held
        let path = localPath(of: exhibit)
        let facts = facts(of: exhibit)
        revise(brief: true) { outcome = $0.start(from: exhibit, localPath: path, facts: facts) }
        if let line = outcome.notice { say(line) }
    }

    /// The one thing to try on a first picture, or nil on every other.
    func firstChange(of exhibit: ImageGenExhibit) -> FirstPictureChange? {
        FirstPictureSteps.change(for: exhibit.id, words: caption(of: exhibit).words)
    }

    /// Asks for it in one press. The picture stays what the next words are about, so they can go on from there.
    func make(_ change: FirstPictureChange, of exhibit: ImageGenExhibit) {
        if !StudioPlatform.emptiesSentBrief {
            let words = caption(of: exhibit).words
            revise(brief: true) { $0.write(change, over: words) }
        }
        if !desk.isHeld(exhibit) { start(from: exhibit) }
        submit(prompt: change.prompt)
    }

    /// Clears the stage and the brief. The pictures stay on the shelf and the renders go on.
    func startOver() { revise(brief: true) { $0.startOver() } }
}

/// Asking for pictures, and taking the asking back.
extension ImageStudio {
    /// Asks for what the brief says: once, or as several from different numbers.
    func submit(prompt words: String, count: Int = 1) {
        let ask = desk.ask(words)
        guard ask.hasWords else { return }
        send(ask, seeds: Self.pinnedSeed.map { [$0] } ?? desk.seeds(count), fromBrief: true)
    }

    /// Asks for a picture again as it was asked for the first time (its own words, shape, size and
    /// starting pictures, whatever the chips say by now) from fresh numbers.
    func again(_ exhibit: ImageGenExhibit, count: Int = 1) {
        withAsk(behind: exhibit) { [weak self] ask in self?.again(ask, count: count) }
    }

    /// The same words, shape and starting pictures in the best the cloud has.
    func paintInMax(_ exhibit: ImageGenExhibit) {
        withAsk(behind: exhibit) { [weak self] ask in self?.again(ask.inCloud(.max)) }
    }

    /// The same for one that is not a picture yet, or never became one.
    func again(_ ask: ImageGenAsk, count: Int = 1) {
        send(ask, seeds: ImageGenDesk.freshSeeds(count))
    }

    /// Puts what a picture was asked for with back in the brief, to be changed.
    func recall(_ exhibit: ImageGenExhibit, then: @escaping @MainActor () -> Void) {
        withAsk(behind: exhibit) { [weak self] ask in
            self?.recall(ask)
            then()
        }
    }

    /// Words of a painter that is not there any more stay with the one that is chosen.
    func recall(_ ask: ImageGenAsk) {
        let isThere = ask.source == .machine ? hasMachine : ask.source != .device || hasDevice
        let brief = isThere ? ask : self.ask(ask, of: slot.source)
        revise(brief: true) { $0.recall(brief) }
        aspectChosen = true
        rememberChoices()
    }

    /// Hands over what a picture was asked for with. One the machine kept may not have been read
    /// yet, in which case its file is asked first.
    func withAsk(
        behind exhibit: ImageGenExhibit, _ then: @escaping @MainActor (ImageGenAsk) -> Void
    ) {
        if let ask = desk.ask(behind: exhibit, facts: facts(of: exhibit)) { return then(ask) }
        guard case .kept(let item) = exhibit, library.facts(of: item) == nil else {
            return say(ImageGenLibraryWords.noWords)
        }
        let library = self.library
        Task { [weak self] in
            let facts = await library.learn(item)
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
    /// could only fail is refused here, where the words still are, rather than there. What was sent
    /// from the brief leaves it only once it is in the line, so a refusal never costs anybody a word.
    func send(_ ask: ImageGenAsk, seeds: [UInt64], fromBrief: Bool = false) {
        guard !isStaged else { return }
        guard ask.cloud == nil else { return sendToCloud(ask, seeds: seeds, fromBrief: fromBrief) }
        guard
            SteerGate.steer({ [weak self] in self?.send(ask, seeds: seeds, fromBrief: fromBrief) })
        else { return }
        guard ask.source == .machine else { return sendToDevice(ask, seeds: seeds, fromBrief: fromBrief) }
        if let seen = sighting, seen.reachable, !seen.available(ask.engine) {
            MidgarLog.info("studio: \(ask.engine.rawValue) is not all there, nothing sent", category: .ui)
            refused = StudioRefused(ask: ask, seeds: seeds)
            StudioPlatform.feel(.warning)
            revise {
                $0.refuse(
                    ImageGenWords.cannotRender(
                        engine: ask.engine, machine: endpoint.shortName,
                        missing: seen.missing(for: ask.engine)))
            }
            return
        }
        join(ask, seeds: seeds, on: endpoint, fromBrief: fromBrief)
    }

    /// Puts it in the line of whoever paints it.
    ///
    /// - Parameter notBefore: when the cloud opens again, for one that waits for that.
    func join(
        _ ask: ImageGenAsk, seeds: [UInt64], on endpoint: ImageGenEndpoint, fromBrief: Bool, notBefore: Date? = nil
    ) {
        refused = nil
        FirstPictureSteps.asked()
        let ahead = desk.out.count
        let jobs = ImageGenQueue.shared.ask(ask, seeds: seeds, on: endpoint, owner: owner, notBefore: notBefore)
        MidgarLog.info(
            "studio: asked for \(jobs.count) \(ask.mode.rawValue) \(ask.cloud.map { "in the cloud at \($0.rawValue)" } ?? (ask.source == .device ? "on this device" : "with \(ask.engine.rawValue)")), \(ahead) ahead",
            category: .ui)
        StudioPlatform.feel(.send)
        let empties = fromBrief && StudioPlatform.emptiesSentBrief
        revise(brief: empties) {
            $0.sent(jobs)
            if empties { $0.spend(ask) }
        }
        if let notBefore {
            say(CloudWords.opens(at: notBefore))
        } else if let first = jobs.first, desk.watching != first.id {
            say(ImageGenJobWords.queued(ahead: ahead))
        }
    }

    /// Sends what was refused after all, painted by an engine the machine does have.
    func sendRefused(with engine: ImageGenEngine) {
        guard var held = refused else { return }
        held.ask.engine = engine
        send(held.ask, seeds: held.seeds, fromBrief: true)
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
        guard !job.endpoint.isCloud else { return retryInCloud(job) }
        guard SteerGate.steer({ [weak self] in self?.retry(job) }) else { return }
        revise { $0.watch(job.id) }
        ImageGenQueue.shared.retry(job.id)
    }

    func putAway(_ job: ImageGenJob) { ImageGenQueue.shared.putAway(job.id) }

    func watch(_ job: ImageGenJob) { revise { $0.watch(job.id) } }

    /// Puts a picture on the stage. One of the machine's own is read and brought as it goes up.
    func show(_ exhibit: ImageGenExhibit) {
        if case .made(let picture) = exhibit, picture.isOnlyHere { return show(remembered: picture) }
        forgive(exhibit)
        if case .kept(let item) = exhibit { library.describe(item) }
        revise { $0.show(exhibit) }
    }

    /// The same for one a notice or a card kept, which may have been made before the app was started.
    func show(remembered picture: ImageGenPicture) {
        forgive(.made(picture))
        revise { $0.show(remembered: picture) }
    }

    /// Takes a picture off the shelf here, with a way to put it back.
    func hide(_ exhibit: ImageGenExhibit) {
        let wasOnStage = desk.exhibit?.id == exhibit.id
        let beside = StudioShelf.neighbour(of: exhibit.id, in: entries)
        if wasOnStage, case .kept(let item) = beside { library.describe(item) }
        reviseHidden { $0.hide(exhibit, revealing: beside) }
        say(
            ImageGenLibraryWords.hiddenNotice,
            offer: StudioOffer(title: ImageGenWords.undoTitle) { [weak self] in
                self?.bringBack(exhibit, onStage: wasOnStage)
            })
    }

    /// Puts back what was hidden the way it was: on the shelf, and on the stage when it was there.
    func bringBack(_ exhibit: ImageGenExhibit, onStage: Bool) {
        unhide(exhibit)
        if onStage { show(exhibit) }
    }

    func unhide(_ exhibit: ImageGenExhibit) { reviseHidden { $0.unhide(exhibit) } }

    /// Changes what is hidden and writes it down, reading first what another surface may have hidden
    /// since, and lets the others read it back. A staged scene is nobody's and stays off the disk.
    private func reviseHidden(_ change: (inout ImageGenDesk) -> Void) {
        guard !isStaged else { return revise(change) }
        revise {
            $0.readHidden()
            change(&$0)
            $0.keepHidden()
        }
        for other in others { other.revise { $0.readHidden() } }
    }

    func showHidden(_ shown: Bool) { revise { $0.showHidden(shown) } }
}
