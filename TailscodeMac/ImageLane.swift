import AppKit
import TailscodeCore

/// The Image lane: `ImageStudio` seen through the seam the shell draws every lane through. It
/// owns the stage and the dock it hands over and answers for everything that is specific to making a
/// picture (what a key means, what a shelf tile is, what the machine pill says) and nothing else;
/// what can be done with a picture or a render is in `ImageLane+Verbs`. A pane in the grid builds its
/// own lane over a studio of its own, so the sheet's picture and a pane's never share a prompt.
@MainActor
final class ImageLane: StudioLane {
    let id = StudioLaneID.image
    let studio: ImageStudio
    let imageStage: StudioStageView
    let imageDock: StudioDockView
    private var watchers: [ObjectIdentifier: LaneWatcher] = [:]

    var onNotice: ((String, StudioOffer?) -> Void)?
    /// A picture is to become a clip: where it opens, for whoever has the Video lane.
    var onAnimate: ((ForgeOpening) -> Void)?

    private struct LaneWatcher {
        weak var owner: AnyObject?
        let notify: (StudioLaneChange) -> Void
    }

    /// What the shelf's tiles and the toolbar wear from a report. The socket sends a census many
    /// times a step, and a report that moves none of these has nothing to lay out.
    private struct ProgressFacts: Equatable {
        struct Report: Equatable {
            let id: String
            let stage: ImageGenProgress.Stage?
            let step: Int?
            let steps: Int?
        }

        let queue: Int
        let reports: [Report]
    }

    private var progressQueued = false
    private var progressFacts: ProgressFacts?

    private var firstPicture: FirstPictureView?
    /// Whether a computer was asked for by name, so the first page does not lead with the cloud.
    var wantsComputer = false {
        didSet { firstPicture?.wantsComputer = wantsComputer }
    }

    /// Follows a computer that is set up while something else paints.
    var meanwhile: PaneLifetime?
    /// Runs while a picture is out in the cloud.
    var ticker: Timer?

    /// The first setup, for as long as there is nothing to paint with or a computer was asked for.
    var cover: NSView? {
        let isNeeded = !studio.hasMachine && (wantsComputer || studio.slot.source == .machine)
        guard FirstPictureView.staged != nil || isNeeded else {
            firstPicture = nil
            return nil
        }
        if let firstPicture { return firstPicture }
        let page = FirstPictureView(
            staged: FirstPictureView.staged, asked: FirstPictureAsk.standing(in: imageDock.text),
            wantsComputer: wantsComputer)
        meanwhile?.cancelAll()
        meanwhile = nil
        page.onOwn = { [weak self] anchor in
            MediaSetupGate.present(endpoint: nil, focus: .pictures, on: anchor.window) {
                self?.studio.adoptNamedMachine()
            }
        }
        page.onAsk = { [weak self] ask in self?.keep(ask) }
        page.onUnfinished = { [weak self] words in self?.imageDock.take(brief: words) }
        page.onReady = { [weak self] endpoint in self?.adopt(endpoint) }
        page.onServers = { [weak page] in
            (page?.window?.windowController as? MainWindowController)?.presentServers()
        }
        page.onPainter = { [weak self, weak page] painter in
            self?.paintFirst(by: painter, whileSettingUp: page?.heardFace.phase == .working)
        }
        page.onComputer = { [weak self] in self?.wantsComputer = true }
        firstPicture = page
        return page
    }

    /// Paints on a computer that has just become ready, from the next picture on.
    func point(at endpoint: ForgeEndpoint) {
        ForgeStore.remember(ForgeRenderer(endpoint: endpoint))
        ForgeRunner.shared.pointAtStoredRenderer()
        studio.adoptNamedMachine()
    }

    private func adopt(_ endpoint: ForgeEndpoint) {
        point(at: endpoint)
        if FirstPictureAsk.standing(in: imageDock.text) != nil, !SteerGate.showsLock { imageDock.submit() }
    }

    /// The words of the first picture, waiting in the box for the machine that will paint it.
    private func keep(_ ask: FirstPictureAsk?) {
        if let ask { studio.follow(aspect: ask.idea?.aspect ?? .square) }
        FirstPictureSteps.ask(ask)
        imageDock.take(brief: ask?.words ?? "")
    }

    var stage: NSView & StudioStaging { imageStage }
    var dock: NSView & StudioDocking { imageDock }
    var desk: ImageGenDesk { studio.desk }

    init(studio: ImageStudio) {
        self.studio = studio
        imageStage = StudioStageView(studio: studio)
        imageDock = StudioDockView(brief: studio)
        imageStage.onVerb = { [weak self] verb in self?.performOnStage(verb) }
        imageStage.onStarter = { [weak self] example in self?.take(example) }
        imageStage.onRemedy = { [weak self] remedy in self?.remedy(remedy) }
        imageStage.onDrop = { [weak self] drops in self?.hold(drops) }
        imageStage.onOpen = { [weak self] in self?.openStage() }
        imageStage.onStep = { [weak self] step in self?.walk(step) }
        imageStage.menuProvider = { [weak self] in self.flatMap { StudioMenuRow.menu($0.stageMenu()) } }
        imageStage.promiseProvider = { [weak self] in self?.promiseOnStage() }
        imageDock.onNotice = { [weak self] line, offer in self?.say(line, offer: offer) }
        imageDock.onOpenMachine = { [weak self] anchor in self?.presentMachine(from: anchor) }
        studio.watch(self) { [weak self] change in self?.studioChanged(change) }
        hearCloud()
        NotificationCenter.default.addObserver(
            self, selector: #selector(rendererChanged), name: ForgeStore.didChange, object: nil)
    }

    /// A renderer was found or named while the first setup stood in its place.
    @objc private func rendererChanged() {
        guard firstPicture != nil, FirstPictureView.staged == nil, studio.door.isOpen else { return }
        studio.adoptDoor()
        studio.recheckMachine()
        tell(.everything)
    }

    isolated deinit {
        studio.unwatch(self)
        ticker?.invalidate()
        meanwhile?.cancelAll()
    }

    func watch(_ owner: AnyObject, _ block: @escaping (StudioLaneChange) -> Void) {
        watchers[ObjectIdentifier(owner)] = LaneWatcher(owner: owner, notify: block)
    }

    func unwatch(_ owner: AnyObject) {
        watchers.removeValue(forKey: ObjectIdentifier(owner))
    }

    /// One line that is not part of any state, said wherever it can be seen: in the viewer while that
    /// covers the Studio.
    func say(_ line: String, offer: StudioOffer? = nil) {
        guard !line.isEmpty else { return }
        if MediaViewer.shared.state.capturesKeys {
            MediaViewer.shared.notify(line)
        } else {
            onNotice?(line, offer)
        }
    }

    private func studioChanged(_ change: ImageStudio.Change) {
        let lane: StudioLaneChange
        switch change {
        case .state:
            lane = .everything
            progressFacts = nil
            keepTime()
        case .progress:
            queueProgress()
            return
        case .sketch:
            lane = .sketch
        case .rewrite:
            imageDock.rewriteChanged()
            return
        case .shelf(let id): lane = id.map { .tile($0) } ?? .shelf
        }
        imageStage.studioChanged(lane)
        imageDock.studioChanged(lane)
        tell(lane)
    }

    func tell(_ change: StudioLaneChange) {
        watchers = watchers.filter { $0.value.owner != nil }
        for watcher in watchers.values { watcher.notify(change) }
    }

    /// The newest report wins and is applied once the run loop has turned, so a burst of socket
    /// messages is one frame of the stage; the shelf and the toolbar are told only when what they
    /// wear (the line of renders and where each has got to) actually moved.
    private func queueProgress() {
        guard !progressQueued else { return }
        progressQueued = true
        DispatchQueue.main.async { [weak self] in MainThread.call { self?.applyProgress() } }
    }

    private func applyProgress() {
        progressQueued = false
        let facts = ProgressFacts(
            queue: studio.queueCount,
            reports: desk.jobs.map {
                ProgressFacts.Report(
                    id: $0.id, stage: $0.progress?.stage, step: $0.progress?.step, steps: $0.progress?.steps)
            })
        guard facts != progressFacts else { return }
        progressFacts = facts
        imageStage.studioChanged(.progress)
        tell(.progress)
    }

    /// The sheet follows the machine the app paints on, wherever that was changed. A pane stays on the
    /// one it was opened for until its own picker says otherwise.
    func prepare() {
        guard !studio.isStaged else { return }
        if studio.isShared { studio.adoptDoor() }
        studio.checkMachine()
        studio.refreshLibrary()
        CloudDesk.shared.look()
        lookForComputer()
    }
}

/// What the toolbar and the shelf read.
extension ImageLane {
    var shelf: [StudioShelfItem] {
        studio.entries.map { StudioShelfItem($0, painter: $0.exhibit.flatMap(studio.mark), facts: studio.library.known(of:)) }
    }

    var selectedTile: String? { StudioShelf.selection(in: studio.entries, desk: desk) }

    var shelfTitle: String {
        desk.showsHidden ? ImageGenLibraryWords.hiddenHeading(desk.hiddenCount)
            : studio.hasMachine ? Localized.text("Shelf") : CloudWords.shelfTitle
    }

    var shelfNote: String? { studio.library.failure }

    var dismissNote: String? { ImageGenSurface.dismissNote(painting: studio.isPainting) }

    var queueCount: Int { studio.queueCount }

    var machine: StudioMachineFact {
        guard studio.slot.source == .machine else { return ownFact }
        let sighting = studio.sighting
        let door = ImageGenDoor(endpoint: studio.endpoint, inherited: studio.door.inherited, sighting: sighting)
        var parts = [door.line ?? ImageGenMachineWords.summary(sighting)]
        if let version = sighting?.version, door.line == nil {
            if !studio.engineBlocked { parts = [Self.readyWord(studio)] }
            parts.append("\(ImageGenMachineWords.versionLabel) \(version)")
        }
        let canPaint = sighting == nil || sighting?.available(studio.slot.engine) == true
        let tone: ActivityTone?
        if studio.isPainting {
            tone = .live
        } else if sighting == nil || sighting?.reachable == false {
            tone = .quiet
        } else if !canPaint {
            tone = .danger
        } else {
            tone = door.tone ?? .live
        }
        return StudioMachineFact(
            name: studio.endpoint.shortName, line: parts.joined(separator: "  ·  "), tone: tone,
            canPaint: canPaint, isWorking: studio.isPainting)
    }

    /// What is left, while the cloud is what paints, and this Mac while that does.
    private var ownFact: StudioMachineFact {
        let reading = studio.slot.paintsInCloud ? CloudDesk.shared.reading : .device
        return StudioMachineFact(
            name: reading.name, line: reading.fact, tone: reading.tone, canPaint: !reading.cannotPaint,
            isWorking: false, symbol: studio.slot.source.symbol)
    }

    private static func readyWord(_ studio: ImageStudio) -> String {
        guard let sighting = studio.sighting else { return ImageGenMachineWords.neverChecked }
        let ready = sighting.readyEngines
        if ready.count == ImageGenEngine.allCases.count {
            return Localized.text("%@ ready", studio.slot.engine.label)
        }
        return ImageGenMachineWords.summary(sighting)
    }

    func face(of id: String) -> StudioTileFace {
        guard let job = studio.entry(id)?.job else { return StudioTileFace() }
        return StudioTileFace(desk.job(job.id) ?? job, sketch: studio.sketch(of: job))
    }

    /// A tile's small copy: the one the machine re-encodes when it has listed the file, else the file
    /// on this Mac.
    func tileThumbnail(_ item: StudioShelfItem) async -> NSImage? {
        guard let entry = studio.entry(item.id), entry.job == nil else { return nil }
        let library = studio.library
        if let kept = entry.item, let held = library.cachedThumbnail(of: kept) { return held }
        if let path = entry.localPath,
            let image = await Task.detached(priority: .userInitiated, operation: {
                FileManager.default.contents(atPath: path).flatMap {
                    ImageLibrary.downsample($0, longestSide: ImageLibrary.tileSide)
                }
            }).value
        {
            return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        }
        guard let kept = entry.item else { return nil }
        library.describe(kept)
        return await library.thumbnail(of: kept)
    }

    func tileFileName(_ item: StudioShelfItem) -> String {
        studio.exhibit(named: item.id).map(studio.fileName(of:)) ?? item.id
    }

    func tileFile(_ item: StudioShelfItem) async -> StudioDragFile? {
        guard let exhibit = studio.exhibit(named: item.id), let url = await studio.file(of: exhibit)
        else { return nil }
        return StudioDragFile(name: studio.fileName(of: exhibit), url: url)
    }

    func tileTooltip(_ item: StudioShelfItem) -> String {
        if item.isJob {
            let line = studio.entry(item.id)?.job?.line() ?? ""
            return [item.words.ellipsized(to: 80), line].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        var parts: [String] = []
        if !item.words.isEmpty { parts.append(item.words.ellipsized(to: 80)) }
        var detail = [item.painter?.title].compactMap { $0 }
        if let date = item.madeAt { detail.append(ImageGenLibraryWords.ago(date)) }
        if let bytes = item.bytes { detail.append(ImageGenFacts.size(bytes)) }
        if !detail.isEmpty { parts.append(detail.joined(separator: " · ")) }
        parts.append(StudioWords.dragOutHint)
        return parts.joined(separator: "\n")
    }

    private func promiseOnStage() -> NSPasteboardWriting? {
        guard case .showing(let exhibit) = desk.stage else { return nil }
        return promise(of: StudioShelfItem(id: exhibit.id, words: ""))
    }
}

/// What the keys do.
extension ImageLane {
    private var hasWords: Bool {
        !imageDock.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The picture the stage's verbs are about: the one on it, also while a failure stands over it.
    var stood: ImageGenExhibit? {
        switch desk.stage {
        case .showing(let exhibit): return exhibit
        case .failed(_, let over): return over
        case .empty, .making: return nil
        }
    }

    func offers(_ key: StudioKey) -> Bool {
        switch key {
        case .generate, .several: return hasWords
        case .stop: return desk.stoppable != nil || studio.draft != nil
        case .enhance: return !studio.enhancing && hasWords
        case .again:
            switch desk.stage {
            case .making, .failed: return true
            case .showing(let exhibit): return studio.hasWords(exhibit)
            case .empty: return hasWords
            }
        case .save, .open, .editThis, .copy: return stood != nil
        case .remove: return desk.watched.map { !$0.isOut || $0.canStop } ?? (stood != nil)
        case .previousTile, .nextTile: return !studio.entries.isEmpty
        case .imageLane, .videoLane, .close: return false
        }
    }

    func title(of key: StudioKey) -> String {
        if key == .remove, desk.watched == nil, stood?.isOnlyHere == true { return CloudWords.deleteTitle + "…" }
        guard key == .remove, let job = desk.watched else { return StudioMenuWords.title(key, lane: id) }
        return job.isOut ? ImageGenWords.stopTitle : ImageGenJobWords.putAway
    }

    func perform(_ key: StudioKey) {
        switch key {
        case .generate: imageDock.submit()
        case .several: imageDock.submit(count: ImageGenAction.severalCount)
        case .stop: if desk.stoppable != nil { studio.stop() } else { studio.dismissRewrite() }
        case .enhance: imageDock.startEnhance()
        case .again: again()
        case .save: performOnStage(StudioStageVerb(.save))
        case .open: openStage()
        case .editThis: performOnStage(StudioStageVerb(.reference))
        case .copy: performOnStage(StudioStageVerb(.copy))
        case .remove: remove()
        case .previousTile: walk(-1)
        case .nextTile: walk(1)
        case .imageLane, .videoLane, .close: break
        }
    }

    /// Another of what is on the stage, whatever stands there: the same render asked for once more,
    /// one that failed tried again, a picture painted afresh, or the words when there is nothing else.
    private func again() {
        switch desk.stage {
        case .making(let job, _): studio.again(job.ask)
        case .failed(let job, _): studio.retry(job)
        case .showing(let exhibit): studio.again(exhibit)
        case .empty: imageDock.submit()
        }
    }

    /// Takes what is on the stage away: a render is stopped, one that failed is put away, and a
    /// picture is hidden, which can be undone. One of the cloud's is on this Mac and nowhere else, so it is
    /// deleted, and that is asked about first.
    private func remove() {
        if let job = desk.watched {
            if !job.isOut { studio.putAway(job) } else if job.canStop { studio.stop(job) }
        } else if let exhibit = stood {
            if exhibit.isOnlyHere { askToDelete(exhibit) } else { hide(exhibit) }
        }
    }

    private func walk(_ step: Int) {
        let entries = studio.entries
        guard let next = StudioShelf.step(from: selectedTile, by: step, in: entries) else { return }
        select(tile: next)
    }

    func select(tile id: String) {
        guard let entry = studio.entry(id), id != selectedTile || desk.refusal != nil else { return }
        if let job = entry.job {
            studio.watch(job)
        } else if let exhibit = entry.exhibit {
            studio.show(exhibit)
        }
    }

    func answersPress(onTile id: String) -> Bool { studio.entry(id) != nil }

    func open(tile id: String) {
        guard let exhibit = studio.entry(id)?.exhibit else { return }
        open(exhibit)
    }

    /// A starter is the first half of a sentence: its words land in the box with the caret at their
    /// end and the shape it was written for is taken, and nothing is sent.
    private func take(_ example: ImageGenBrief.Example) {
        imageDock.take(brief: example.prompt)
        studio.follow(aspect: example.aspect)
        if example.id == "cutout", studio.slot.cutoutApplies { studio.setCutout(true) }
    }

    private func remedy(_ remedy: StudioRemedy) {
        switch remedy {
        case .retry: desk.watched.map(studio.retry)
        case .putAway: desk.watched.map(studio.putAway)
        case .wake: studio.recheckMachine()
        case .useEngine(let engine): studio.sendRefused(with: engine)
        case .machine, .missing: presentComputer(from: imageStage)
        case .cloud(let act, _): studio.take(act)
        case .instead(let other): studio.paintTrouble(by: other.source)
        case .reuse: break
        }
    }

    func take(from pasteboard: NSPasteboard) -> Bool { hold(StudioDrop.taken(from: pasteboard)) }

    /// Starts the next picture from what was handed over, and says whether there was anything to
    /// start from.
    @discardableResult
    func hold(_ drops: [StudioDrop]) -> Bool {
        guard !drops.isEmpty else { return false }
        StudioDrop.hold(drops, in: studio) { [weak self] held in
            guard held else { return }
            self?.imageDock.focusWords()
        }
        return true
    }

    /// What stands behind the pill: everybody there is to paint with, which the first of the chips opens as well.
    func presentMachine(from anchor: NSView) {
        let menu = StudioChipMenu.menu(for: .field(.engine), studio: studio) {}
        menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.isFlipped ? anchor.bounds.maxY + 4 : -4), in: anchor)
    }

    /// What the machine can paint with, as the shared checklist for images and video led by pictures:
    /// the same one the video lane and the servers window open. Changing the machine goes through the
    /// renderer picker and returns to the checklist, and the studio paints on the one that was named.
    func presentComputer(from anchor: NSView) {
        MediaSetupGate.present(
            endpoint: studio.endpoint.forgeEndpoint, focus: .pictures, on: anchor.window,
            onChanged: studio.adoptNamedMachine)
    }
}
