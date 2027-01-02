import Foundation

/// What a stage is showing, decided in one place so a phone, a Mac and a GTK pane cannot disagree
/// about whether the picture somebody is looking at may be taken away from them.
public enum ImageGenStage: Sendable, Equatable {
    case empty
    case showing(ImageGenExhibit)
    /// A picture on its way, over whatever was there before it.
    case making(ImageGenJob, over: ImageGenExhibit?)
    /// One that did not arrive. What was there before it stays, with everything it can still do.
    case failed(ImageGenJob, over: ImageGenExhibit?)
}

/// What is held dimmed on a stage until a render has something of its own to show.
public enum ImageGenUnderlay: Sendable, Equatable {
    case changing(ImageGenReference)
    case previous(ImageGenExhibit)
}

/// The Studio's whole state between the brief and the pictures: what has been asked for, which of
/// it is on the stage, and what the next press would start from.
///
/// Several pictures can be on their way at once, so the stage has a rule instead of a phase. It
/// follows the render a person is watching, and it never moves while they are looking at a picture:
/// one that lands meanwhile takes its place on the shelf and wears a mark until it is seen.
///
/// A plain value with no clock and no network in it. A client holds one on its own thread, feeds it
/// what the queue says, and draws what it answers.
public struct ImageGenDesk: Sendable, Equatable {
    /// The brief: the words, the choices, the pictures the next render starts from, and the
    /// pictures made since the app was opened.
    public var slot: ImageGenSlot
    /// Everything this surface has asked for and not yet got, failures not yet put away included,
    /// in the order it was asked for.
    public private(set) var jobs: [ImageGenJob] = []
    /// The render the stage follows, when it is following one.
    public private(set) var watching: String?
    /// One of the machine's own pictures, put on the stage by hand.
    public private(set) var kept: ImageGenLibraryItem?
    /// The stage was cleared by hand, and stays clear until something is put on it.
    public private(set) var isClear = false
    /// Pictures that landed while something else was on the stage and have not been looked at.
    public private(set) var unseen: Set<String> = []
    public private(set) var hidden: ImageGenHidden
    /// Whether the shelf is showing what was put out of sight.
    public private(set) var showsHidden = false
    /// Why nothing was sent, when the last press could not honestly start anything.
    public private(set) var refusal: String?

    public init(slot: ImageGenSlot, hidden: ImageGenHidden = ImageGenHidden()) {
        self.slot = slot
        self.hidden = hidden
    }

    /// What happened, and how much of the surface has to be drawn again because of it.
    public enum News: Sendable, Equatable {
        case nothing
        case changed
        /// The render on the stage is a step further along, and nothing else moved.
        case progressed
        /// The same for one that is only a tile.
        case tile(String)
        case sketched(String)
        case landed(ImageGenPicture, onStage: Bool, left: Int)
        case failed(ImageGenJob, onStage: Bool)
    }

    /// The picture that is, or was last, on the stage: the one put there, else the newest made here.
    public var exhibit: ImageGenExhibit? {
        if let kept { return .kept(kept) }
        guard !isClear, let made = slot.onStage else { return nil }
        return .made(made)
    }

    public var stage: ImageGenStage {
        if let watched {
            return watched.isOut
                ? .making(watched, over: exhibit) : .failed(watched, over: exhibit)
        }
        return exhibit.map(ImageGenStage.showing) ?? .empty
    }

    public var watched: ImageGenJob? { watching.flatMap(job) }

    public func job(_ id: String) -> ImageGenJob? { jobs.first { $0.id == id } }

    /// What is still on its way, the one being painted first.
    /// One that waits for Cloud to open is not: nothing is being done about it.
    public var out: [ImageGenJob] { jobs.filter { $0.isOut && !$0.isPostponed() } }

    public var isWaiting: Bool { !out.isEmpty }

    /// The one job a stop with no other address means: the one on the stage, else the one being
    /// painted, else the next.
    public var stoppable: ImageGenJob? {
        if let watched, watched.canStop { return watched }
        let stoppable = out.filter(\.canStop)
        return stoppable.first(where: \.isPainting) ?? stoppable.first
    }
}

extension ImageGenDesk {
    /// Folds in what the queue said.
    public mutating func take(_ event: ImageGenQueueEvent) -> News {
        switch event {
        case .moved(let job):
            keep(job)
            return .changed
        case .progressed(let job):
            guard self.job(job.id) != nil else { return .nothing }
            keep(job)
            return watching == job.id ? .progressed : .tile(job.id)
        case .sketched(let job, _):
            return self.job(job.id) == nil ? .nothing : .sketched(job.id)
        case .failed(let job):
            keep(job)
            return .failed(job, onStage: watching == job.id)
        case .removed(let job):
            jobs.removeAll { $0.id == job.id }
            if watching == job.id {
                watching = nil
                followNext()
            }
            return .changed
        case .landed(let landing):
            return land(landing)
        }
    }

    /// A job as it now stands. One nobody here has heard of came from a pane that closed or from
    /// before the app was opened, and a stage with nothing on it follows it.
    private mutating func keep(_ job: ImageGenJob) {
        if let index = jobs.firstIndex(where: { $0.id == job.id }) {
            let moved = jobs[index].askedAt != job.askedAt
            jobs[index] = job
            if moved { order() }
            return
        }
        jobs.append(job)
        order()
        followNext()
    }

    private mutating func order() {
        jobs.sort { ($0.askedAt, $0.batch?.index ?? 0) < ($1.askedAt, $1.batch?.index ?? 0) }
    }

    /// Gives a stage with nothing on it the render that is nearest to being a picture.
    private mutating func followNext() {
        guard watching == nil, exhibit == nil, !isClear else { return }
        watching = (out.first(where: \.isPainting) ?? out.first)?.id
    }

    /// Takes on renders asked for before this surface was here to ask: at launch, or from a pane
    /// that has closed.
    public mutating func join(_ earlier: [ImageGenJob]) {
        for job in earlier { keep(job) }
    }

    private mutating func land(_ landing: ImageGenLanding) -> News {
        let watched = watching == landing.job.id
        let takesStage = watched || (watching == nil && exhibit == nil)
        if !takesStage, kept == nil, slot.selected == nil { slot.show(slot.onStage?.path) }
        jobs.removeAll { $0.id == landing.job.id }
        for index in jobs.indices where jobs[index].batch?.id == landing.job.batch?.id {
            jobs[index].batch?.landed += 1
        }
        slot.pictures.insert(landing.picture, at: 0)
        if takesStage {
            watching = nil
            kept = nil
            isClear = false
            slot.show(landing.picture.path)
        } else {
            unseen.insert(ImageGenExhibit.made(landing.picture).id)
        }
        return .landed(landing.picture, onStage: takesStage, left: landing.left)
    }

    /// Jobs this surface has just asked for. The stage goes to the first of them unless another is
    /// already on its way, in which case they wait their turn on the shelf.
    ///
    /// Heard of twice when the queue's own word of a job is already here, which changes nothing.
    public mutating func sent(_ asked: [ImageGenJob]) {
        let mine = Set(asked.map(\.id))
        let busy = jobs.contains { $0.isOut && !mine.contains($0.id) }
        let staying = watched.map { $0.isOut && !mine.contains($0.id) } ?? (exhibit != nil && busy)
        refusal = nil
        for job in asked where self.job(job.id) == nil { keep(job) }
        guard let first = asked.first else { return }
        slot.seed.last = asked.last?.seed
        if !staying, self.job(first.id) != nil { watching = first.id }
    }

    /// Empties the brief once it is on its way, words and starting pictures together, the way a message
    /// leaves its box. The choices stay, and so does a brief that has been changed since.
    ///
    /// - Returns: whether there was anything of it left to clear.
    @discardableResult
    public mutating func spend(_ ask: ImageGenAsk) -> Bool {
        let held = self.ask(slot.promptDraft)
        guard held.prompt == ask.prompt, held.references == ask.references else { return false }
        slot.promptDraft = ""
        slot.releaseAllReferences()
        return true
    }

    /// Writes a first change over the words of the picture it changes, in a box that stays written, so the
    /// next press asks for what the box says. Words written since are the person's and stay.
    public mutating func write(_ change: FirstPictureChange, over words: String) {
        let held = slot.promptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard held.isEmpty || held == words.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        slot.promptDraft = change.prompt
    }

    /// Puts the words and starting pictures of a render that was stopped back in the brief, where the
    /// brief is still empty and nothing else that press asked for is out.
    ///
    /// - Returns: whether they were put back.
    @discardableResult
    public mutating func giveBack(_ stopped: ImageGenJob) -> Bool {
        let isBlank =
            slot.references.isEmpty
            && slot.promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let goesOn = stopped.batch.map { press in out.contains { $0.batch?.id == press.id } } ?? false
        guard stopped.isOut, isBlank, !goesOn else { return false }
        slot.promptDraft = stopped.ask.prompt
        slot.references = stopped.ask.references
        return true
    }

    /// Whether what is on the stage has words an empty brief could have back. A render still out offers
    /// its own under the stage, and a picture put in the brief on purpose is not to be swapped for others.
    public func canRecallStage(hasWords: Bool) -> Bool {
        guard slot.references.isEmpty else { return false }
        switch stage {
        case .showing: return hasWords
        case .failed: return true
        case .empty, .making: return false
        }
    }

    /// Nothing was sent, and why.
    public mutating func refuse(_ reason: String) { refusal = reason }

    public mutating func forgetRefusal() { refusal = nil }
}

extension ImageGenDesk {
    /// One line for the strip over a pane: what this desk is about right now.
    public var title: String {
        switch stage {
        case .empty, .showing(.kept):
            return ImageGenEntryPoint.title
        case .making(let job, _):
            return Localized.text(
                "%@ · %@", job.ask.painterName,
                job.ask.prompt.ellipsized(to: 38))
        case .failed(let job, _):
            return job.ask.prompt.ellipsized(to: 46)
        case .showing(.made(let picture)):
            return picture.prompt.ellipsized(to: 42)
        }
    }

    /// What stays on the stage under a render with nothing of its own to show yet. A picture being
    /// changed comes before whatever happened to be there, because it is the one the result takes
    /// the place of; under one that failed, what was there comes first, because its verbs still work.
    public var underlay: ImageGenUnderlay? {
        switch stage {
        case .empty, .showing:
            return nil
        case .making(let job, let over):
            let held = job.ask.references
            let shown = over?.reference()
            let changing = held.first { reference in shown.map(reference.isSame) ?? false } ?? held.first
            return changing.map(ImageGenUnderlay.changing) ?? over.map(ImageGenUnderlay.previous)
        case .failed(let job, let over):
            return over.map(ImageGenUnderlay.previous)
                ?? job.ask.references.first.map(ImageGenUnderlay.changing)
        }
    }

    /// Why there is still another picture under a render.
    public var underNote: String? {
        guard case .making = stage else { return nil }
        switch underlay {
        case .changing: return ImageGenStudioWords.editingShownNote
        case .previous: return ImageGenStudioWords.previousShownNote
        case nil: return nil
        }
    }

    /// Puts a render on the stage, to be watched.
    public mutating func watch(_ id: String) {
        guard job(id) != nil else { return }
        watching = id
        refusal = nil
    }

    /// Puts a picture on the stage. One of the machine's that was also made here is shown as the
    /// one made here, because that copy has its bytes and its cost already.
    public mutating func show(_ exhibit: ImageGenExhibit) {
        let made = slot.pictures.first {
            ImageGenExhibit.made($0).id == exhibit.id
        }
        if let made {
            kept = nil
            slot.show(made.path)
        } else if case .kept(let item) = exhibit {
            kept = item
            slot.show(nil)
        } else {
            return
        }
        watching = nil
        isClear = false
        refusal = nil
        unseen.remove(exhibit.id)
    }

    /// Puts a picture a notice or a card kept on the stage. The app may have been closed since it landed, and
    /// a desk begins with none of what was made before it, so one it does not know takes its place among them.
    public mutating func show(remembered picture: ImageGenPicture) {
        let id = ImageGenExhibit.made(picture).id
        if !slot.pictures.contains(where: { ImageGenExhibit.made($0).id == id }) {
            let place = slot.pictures.firstIndex { $0.madeAt < picture.madeAt } ?? slot.pictures.endIndex
            slot.pictures.insert(picture, at: place)
        }
        show(.made(picture))
    }

    /// Clears the stage and the brief. Every picture stays on the shelf and every render goes on.
    public mutating func startOver() {
        watching = nil
        kept = nil
        isClear = true
        refusal = nil
        slot.clearStage()
    }

    /// Whether there is anything for a start over to clear.
    public var canStartOver: Bool {
        watching != nil || exhibit != nil || !slot.references.isEmpty || refusal != nil
            || !slot.promptDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Points the desk at another machine. The brief goes along, with the pictures it can take: one
    /// that only the old machine holds cannot be opened on the new one. Renders already out are
    /// followed where they are.
    public mutating func move(to endpoint: ImageGenEndpoint) {
        guard endpoint != slot.endpoint else { return }
        var fresh = ImageGenSlot(
            endpoint: endpoint, engine: slot.engine, aspect: slot.aspect, size: slot.size,
            detail: slot.detail)
        fresh.negative = slot.negative
        fresh.cutout = slot.cutout
        fresh.cloud = slot.cloud
        fresh.cloudModel = slot.cloudModel
        fresh.onDevice = slot.onDevice
        fresh.seed.held = slot.seed.held
        fresh.promptDraft = slot.promptDraft
        fresh.references = slot.references.compactMap(\.leavingMachine)
        slot = fresh
        kept = nil
        isClear = false
        unseen = []
        refusal = nil
    }
}

extension ImageGenDesk {
    /// The brief as it stands, with these words in it.
    public func ask(_ words: String) -> ImageGenAsk {
        let ask = ImageGenAsk(
            prompt: words.trimmingCharacters(in: .whitespacesAndNewlines),
            negative: slot.paintsInCloud ? "" : slot.negative, engine: slot.engine, aspect: slot.aspect,
            size: slot.size, detail: slot.detail, cutout: slot.cutout && slot.cutoutApplies,
            references: slot.references, cloud: slot.paintsInCloud ? slot.cloud : nil)
        return slot.paintsOnDevice ? ask.onThisDevice : ask
    }

    /// What a picture was asked for with, to be asked for again: its own words, shape, size and
    /// starting pictures rather than whatever the chips say by now.
    public func ask(behind exhibit: ImageGenExhibit, facts: ImageGenLibraryFacts? = nil)
        -> ImageGenAsk?
    {
        let ask: ImageGenAsk?
        switch known(exhibit) {
        case .made(let picture): ask = picture.ask(on: slot.endpoint.address)
        case .kept: ask = facts?.ask(engine: slot.engine)
        }
        guard let ask, ask.hasWords else { return nil }
        return ask
    }

    /// The same picture as the one made here where this desk made it, which says what it was asked
    /// for with; a shelf or a notice may name it only as the machine's file.
    private func known(_ exhibit: ImageGenExhibit) -> ImageGenExhibit {
        slot.pictures.map(ImageGenExhibit.made).first { $0.id == exhibit.id } ?? exhibit
    }

    /// The numbers a press of Generate paints from. A held number is where they start, so several
    /// from it can each be asked for again by name; otherwise each is a fresh roll.
    public func seeds(_ count: Int) -> [UInt64] {
        guard let held = slot.seed.held else { return Self.freshSeeds(count) }
        return (0..<UInt64(max(1, count))).map { held &+ $0 }
    }

    /// Fresh numbers, for asking again: the point of that press is a different picture, and a held
    /// number would paint the same one.
    public static func freshSeeds(_ count: Int) -> [UInt64] {
        (0..<max(1, count)).map { _ in UInt64.random(in: 1...0xFFFF_FFFF) }
    }

    /// The number a picture was painted from.
    public func seed(of exhibit: ImageGenExhibit, facts: ImageGenLibraryFacts? = nil) -> UInt64? {
        switch known(exhibit) {
        case .made(let picture): return picture.seed
        case .kept: return facts?.recipe?.seed
        }
    }

    /// The number a hold would take: the picture's on the stage, because that is the one somebody
    /// looking at it means, else the last one rolled.
    public func seedToHold(facts: ImageGenLibraryFacts? = nil) -> UInt64? {
        watched?.seed ?? exhibit.flatMap { seed(of: $0, facts: facts) } ?? slot.seed.last
    }

    /// Holds that number, or lets the one being held go.
    public mutating func toggleSeed(facts: ImageGenLibraryFacts? = nil) {
        slot.seed.held = slot.seed.isHeld ? nil : seedToHold(facts: facts)
    }

    /// Puts what a picture was asked for with back in the brief, to be changed and asked for again. One the
    /// device painted says nothing about the shape and the engine of the next one on a computer.
    public mutating func recall(_ ask: ImageGenAsk) {
        slot.promptDraft = ask.prompt
        slot.references = ask.references
        slot.cloud = ask.cloud
        slot.onDevice = ask.source == .device
        refusal = nil
        guard !slot.onDevice else { return }
        slot.negative = ask.negative
        slot.engine = ask.engine
        slot.aspect = ask.aspect
        slot.size = ask.size
        slot.detail = ask.detail
        slot.cutout = ask.cutout
    }

    public enum Start: Sendable, Equatable {
        /// It is what the next render starts from already.
        case held
        case replaced
        /// Added beside the others, as this one of them.
        case added(Int)
        /// It starts from as many as it can already.
        case full(Int)
        /// It is on another machine and there is no copy of it here to send.
        case elsewhere

        /// What a person is told, where the brief itself does not make it plain. The name matters
        /// the moment there are two, because the words have to call each by it.
        public var notice: String? {
            switch self {
            case .replaced: return nil
            case .held: return Localized.text("The next render starts from this already")
            case .added(let place):
                return Localized.text("Added as %@", ImageGenWords.referenceSlot(place))
            case .full(let most):
                return Localized.text("A render can start from %@ pictures at most", "\(most)")
            case .elsewhere:
                return Localized.text("This picture is on another machine, with no copy here to send")
            }
        }
    }

    /// Makes a picture what the next render starts from.
    ///
    /// Going on from a result is the ordinary case: a picture made from exactly what the brief is
    /// holding takes its place. Otherwise what is held was put there for a reason, and the picture
    /// joins it.
    @discardableResult
    public mutating func start(
        from exhibit: ImageGenExhibit, localPath: String? = nil, facts: ImageGenLibraryFacts? = nil
    ) -> Start {
        guard !isHeld(exhibit) else { return .held }
        guard let reference = reference(to: known(exhibit), localPath: localPath) else {
            return .elsewhere
        }
        let origin = ask(behind: exhibit, facts: facts)
        if slot.references.isEmpty || origin?.startedFrom(slot.references) == true {
            slot.references = [reference]
            return .replaced
        }
        return attach(reference)
    }

    /// Adds a picture from anywhere to what the next render starts from. The first one is plain to see in
    /// the brief; each after it is told its name.
    @discardableResult
    public mutating func attach(_ reference: ImageGenReference) -> Start {
        guard !slot.holds(reference) else { return .held }
        guard slot.attach(reference) else { return .full(slot.referenceLimit) }
        return slot.references.count == 1 ? .replaced : .added(slot.references.count)
    }

    /// Takes in a picture somebody brought from elsewhere in the app. It is what they came to work on, so
    /// it takes the place of the one held before it and the stage is cleared for it: pictures looked at
    /// one after another never pile up in an edit of the last. Several held together were gathered for
    /// one render, and until that has been asked for the picture joins them, under the next name the
    /// words can call. A render still out keeps the stage, and nothing leaves the shelf.
    @discardableResult
    public mutating func bring(_ reference: ImageGenReference) -> Start {
        refusal = nil
        if slot.references.count > 1, !hasPaintedFromHeld {
            let outcome = attach(reference)
            if case .full = outcome { return outcome }
            clearStageUnlessWatching()
            return outcome
        }
        let isHeld = slot.references.first?.isSame(as: reference) == true && slot.references.count == 1
        if !isHeld { slot.references = [reference] }
        clearStageUnlessWatching()
        return isHeld ? .held : .replaced
    }

    /// Whether a render has been asked for from exactly what is held, so that it has done what it was
    /// put there for.
    private var hasPaintedFromHeld: Bool {
        slot.pictures.contains { $0.ask?.startedFrom(slot.references) == true }
            || jobs.contains { $0.ask.startedFrom(slot.references) }
    }

    private mutating func clearStageUnlessWatching() {
        guard watched?.isOut != true else { return }
        watching = nil
        kept = nil
        isClear = true
        slot.show(nil)
    }

    public func isHeld(_ exhibit: ImageGenExhibit) -> Bool {
        slot.holds(exhibit.reference())
    }

    /// A picture as something this machine can be handed. One painted elsewhere, before the Studio
    /// was pointed here, goes as the bytes held on this device: its name means nothing on this one.
    private func reference(to exhibit: ImageGenExhibit, localPath: String?) -> ImageGenReference? {
        let reference = exhibit.reference(localPath: localPath)
        guard case .made(let picture) = exhibit, let machine = picture.machine,
            machine != slot.endpoint.address
        else { return reference }
        return reference.leavingMachine
    }
}

extension ImageGenDesk {
    /// Puts a picture out of sight on this device. The file is the machine's and stays there, which
    /// is why this is not a deletion and can be undone.
    ///
    /// A stage it was on turns to `next`, what stood beside it on the shelf, so going through a
    /// press's worth of variants and putting away the ones that missed is one gesture each.
    public mutating func hide(_ exhibit: ImageGenExhibit, revealing next: ImageGenExhibit? = nil) {
        if let id = exhibit.libraryID {
            hidden.hide(id, on: slot.endpoint)
        } else if case .made(let picture) = exhibit {
            slot.discard(picture.path)
        }
        unseen.remove(exhibit.id)
        guard self.exhibit?.id == exhibit.id else { return }
        kept = nil
        if watching == nil, let next, next.id != exhibit.id, !isHidden(next) { return show(next) }
        let newest = slot.pictures.first {
            !isHidden(.made($0)) && ImageGenExhibit.made($0).id != exhibit.id
        }
        slot.show(newest?.path)
        isClear = newest == nil
    }

    /// Puts one back. The last of them closes the list of what is hidden, which would otherwise be
    /// an empty shelf.
    public mutating func unhide(_ exhibit: ImageGenExhibit) {
        guard let id = exhibit.libraryID else { return }
        hidden.unhide(id, on: slot.endpoint)
        if hiddenCount == 0 { showsHidden = false }
    }

    public func isHidden(_ exhibit: ImageGenExhibit) -> Bool {
        exhibit.libraryID.map { hidden.holds($0, on: slot.endpoint) } ?? false
    }

    public var hiddenCount: Int { hidden.count(on: slot.endpoint) }

    public mutating func showHidden(_ shown: Bool) { showsHidden = shown }
}

/// The pictures put out of sight on this device, for each machine that keeps them.
public struct ImageGenHidden: Sendable, Equatable, Codable {
    /// How many are remembered for one machine. Past that the longest hidden come back, which on a
    /// shelf ordered by age is far below anything anybody scrolls to.
    static let limit = 500

    private var machines: [String: [String]] = [:]

    public init() {}

    mutating func hide(_ id: String, on machine: ImageGenEndpoint) {
        var ids = machines[machine.displayHost] ?? []
        guard !ids.contains(id) else { return }
        ids.append(id)
        machines[machine.displayHost] = Array(ids.suffix(Self.limit))
    }

    mutating func unhide(_ id: String, on machine: ImageGenEndpoint) {
        machines[machine.displayHost]?.removeAll { $0 == id }
    }

    public func holds(_ id: String, on machine: ImageGenEndpoint) -> Bool {
        machines[machine.displayHost]?.contains(id) ?? false
    }

    public func ids(on machine: ImageGenEndpoint) -> Set<String> {
        Set(machines[machine.displayHost] ?? [])
    }

    public func count(on machine: ImageGenEndpoint) -> Int {
        machines[machine.displayHost]?.count ?? 0
    }
}

/// The brief as it was left, so an app that is closed halfway through a sentence opens on it.
public struct ImageGenDraft: Sendable, Equatable, Codable {
    public var words: String
    public var negative: String
    public var cutout: Bool
    public var references: [ImageGenReference]
    public var heldSeed: UInt64?
    /// The machine the kept pictures among the references are on.
    public var machine: String
    public var at: Date

    /// A brief older than this was abandoned rather than interrupted.
    static let lifetime: TimeInterval = 14 * 86_400

    public var isEmpty: Bool {
        words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && references.isEmpty
            && negative.isEmpty && heldSeed == nil && !cutout
    }
}

extension ImageGenDesk {
    public func draft(at moment: Date = Date()) -> ImageGenDraft {
        ImageGenDraft(
            words: slot.promptDraft, negative: slot.negative, cutout: slot.cutout,
            references: slot.references, heldSeed: slot.seed.held,
            machine: slot.endpoint.address, at: moment)
    }

    /// Goes on from a brief left earlier. A photo that has since been cleared away is dropped, and
    /// so is a picture only another machine keeps.
    public mutating func restore(_ draft: ImageGenDraft, now: Date = Date()) {
        guard now.timeIntervalSince(draft.at) < ImageGenDraft.lifetime else { return }
        slot.promptDraft = draft.words
        slot.negative = draft.negative
        slot.cutout = draft.cutout
        slot.seed.held = draft.heldSeed
        slot.references = draft.references.compactMap { reference in
            let path = ImageGenFiles.current(reference.path)
            let here = FileManager.default.fileExists(atPath: path)
            let moved = ImageGenReference(path: here ? path : "", kept: reference.kept)
            guard reference.kept != nil else { return here ? moved : nil }
            return draft.machine == slot.endpoint.address ? moved : moved.leavingMachine
        }
    }

    /// Reads back what this device wrote down: the brief that was left, and what was hidden.
    public mutating func restore(from ledger: ImageGenLedger = .shared) {
        readHidden(from: ledger)
        if let draft: ImageGenDraft = ledger.read(.draft) { restore(draft) }
    }

    /// Takes on what is hidden as it was last written down. A desk with several surfaces reads it
    /// before changing it, because another of them may have hidden something since.
    public mutating func readHidden(from ledger: ImageGenLedger = .shared) {
        hidden = ledger.read(.hidden) ?? ImageGenHidden()
        if hiddenCount == 0 { showsHidden = false }
    }

    /// Writes the brief down, or takes the page away when there is nothing on it.
    public func keepDraft(in ledger: ImageGenLedger = .shared) {
        let draft = draft()
        ledger.write(draft.isEmpty ? nil : draft, on: .draft)
    }

    public func keepHidden(in ledger: ImageGenLedger = .shared) {
        ledger.write(hidden, on: .hidden)
    }
}
