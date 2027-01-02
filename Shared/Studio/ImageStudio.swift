import Foundation
import ImageIO
import MidgarCore
import TailscodeCore

/// The Studio's image lane, held above whatever is drawing it: the desk, the machine's folder and
/// the pictures decoded for either.
///
/// The renders are not its own. The app has one queue, which follows each picture by name until it
/// lands, so closing a surface, quitting or losing the connection leaves every one of them where it
/// was. This is what one surface makes of its share: which of them is on the stage, what the next
/// press would start from, and the pixels for both. The sheet has one of these for as long as the app
/// runs, and a pane in the grid has its own, so the two never share a prompt; what a closed pane had
/// asked for lands in the sheet's.
@MainActor
final class ImageStudio {
    /// What changed, so a surface redraws only what that is: a sketch is one layer's contents and a
    /// step is one line and one bar, and a surface that rebuilt itself for each would spend the
    /// whole render on layout.
    enum Change: Equatable {
        case state
        case progress
        case sketch
        case rewrite
        case shelf(String?)
    }

    /// The shared studio changed in a way a surface outside it shows: what is out, what is held, what
    /// was chosen. A sketch or a step is only for whoever watches the studio itself.
    static let didChange = Notification.Name("tailscode.imageStudio.didChange")
    static let shared = ImageStudio(endpoint: nil, owner: ImageGenQueue.mainOwner)
    /// The same once anything has asked for it, for whoever must not be the first to.
    private(set) static weak var awake: ImageStudio?
    /// Every studio there is, the sheet's and the panes', for what one of them does to all.
    private static let all = NSHashTable<ImageStudio>.weakObjects()

    private(set) var desk: ImageGenDesk
    private(set) var library: ImageLibrary
    /// The name the queue knows this surface's renders by.
    let owner: String
    /// The picture that has just landed on the stage and has yet to fade in over its sketch.
    private(set) var arriving: String?
    /// The machine being asked whether it is there, while one is.
    private var looking: ImageGenEndpoint?
    private(set) var isStaged = false
    private(set) var stagedSighting: ImageGenSighting?
    /// Whether the scene put on by hand has a computer in it.
    private(set) var stagesMachine = true

    /// What was asked for when the machine could not have painted it, for the remedy that sends it
    /// after all.
    var refused: StudioRefused?
    /// The cloud being asked whether a press may go, while it is.
    var asking: Task<Void, Never>?
    /// The pictures the cloud or the device itself made, which are on this device and nowhere else.
    var ownPictures: [ImageGenPicture] = [] {
        didSet { ownSources = Set(ownPictures.map(\.source)) }
    }
    private(set) var ownSources: Set<PaintSource> = []
    /// Where the device stands as a painter, as of the last time the studio was opened or the device said so.
    var device = ImageStudio.deviceStanding
    /// Whether it has everything it paints with.
    var hasDevice: Bool { device == .ready }

    private(set) var draft: ImageGenRewriteDraft?
    /// Whether a paragraph is being written, from the press rather than from its first word: finding
    /// who writes it can take a moment of its own.
    private(set) var enhancing = false
    /// Whether the shape was picked by hand in this studio's life. A chosen shape is kept by the
    /// helper; an inherited one is the helper's to improve on.
    var aspectChosen = false
    private(set) var helperServers: [YourModelServer] = []
    private(set) var surveying = false
    private var surveyors: [@MainActor ([YourModelServer]) -> Void] = []

    /// One line for whoever is showing this studio, with what can be done about it when something
    /// can.
    var noticeHandler: ((String, StudioOffer?) -> Void)?
    /// What only a screen can do about a cloud picture, for whichever one is showing this studio.
    var stepHandler: ((CloudStep) -> Bool)?

    private var merged: [StudioShelfEntry]?
    /// The newest sketch of each render that has sent one, by the job's name.
    private var sketches: [String: CGImage] = [:]
    private let bitmaps = NSCache<NSString, Bitmap>()
    private var loading: Set<String> = []
    private var unreadable = StudioFailureLedger()
    private var checked = false
    private let rewriter = ImageGenRewriter(home: StudioPlatform.home)
    private var watchers: [ObjectIdentifier: Watcher] = [:]
    private var pendingDraft: Timer?

    /// A decoded picture, boxed because a cache holds objects and a `CGImage` is a Core Foundation
    /// reference that is not one.
    private final class Bitmap {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private struct Watcher {
        weak var owner: AnyObject?
        let notify: (Change) -> Void
    }

    /// A machine named for a headless run — `TAILSCODE_IMAGE_ENDPOINT` — so the harness can point
    /// the studio at a stand-in ComfyUI for screenshots without touching what the person has filed.
    /// Debug builds only; the installed app answers to the door alone.
    static var pinnedEndpoint: ImageGenEndpoint? {
        #if DEBUG
            guard let raw = ProcessInfo.processInfo.environment["TAILSCODE_IMAGE_ENDPOINT"],
                !raw.isEmpty
            else { return nil }
            return ImageGenEndpoint(address: raw)
        #else
            return nil
        #endif
    }

    /// A seed named for a headless run — `TAILSCODE_IMAGE_SEED` — so a stand-in machine that hands
    /// back a picture it already rendered can be given the seed that picture was made with, and the
    /// caption under it states what is true of the picture. Debug builds only.
    static var pinnedSeed: UInt64? {
        #if DEBUG
            return ProcessInfo.processInfo.environment["TAILSCODE_IMAGE_SEED"].flatMap { UInt64($0) }
        #else
            return nil
        #endif
    }

    /// Whether somebody said which machine this one paints on, as a pane of the grid may, whatever the app
    /// itself has on file.
    private(set) var hasNamedMachine: Bool

    init(endpoint: ImageGenEndpoint?, owner: String = ImageGenQueue.owner(of: PaneID())) {
        self.owner = owner
        hasNamedMachine = endpoint != nil || Self.pinnedEndpoint != nil
        let resolved =
            endpoint ?? Self.pinnedEndpoint ?? ImageGenDoor.current().endpoint
            ?? ImageGenEndpoint(host: "127.0.0.1")
        desk = ImageGenDesk(
            slot: ImageGenSlot(
                endpoint: resolved, engine: ImageGenStore.engine(), aspect: ImageGenStore.aspect(),
                size: ImageGenStore.size(), detail: ImageGenStore.detail()))
        desk.slot.cloud = ImageGenStore.cloud()
        desk.slot.cloudModel = CloudDesk.shared.model
        library = ImageLibrary(endpoint: resolved)
        ownPictures = PictureVault.everything
        bitmaps.countLimit = 10
        bitmaps.totalCostLimit = StudioPlatform.stageBytes
        wireLibrary()
        listen()
        Self.all.add(self)
        _ = Self.hearsCloud
        if isShared {
            desk.restore()
            Self.awake = self
        } else {
            desk.readHidden()
        }
        desk.join(ImageGenQueue.shared.jobs(of: owner))
        standOnDevice()
    }

    /// Goes on with whatever was being painted when the app was last closed. The sheet's studio is
    /// only built for it when there is something to follow; otherwise it waits to be opened.
    static func resume() {
        if !ImageGenQueue.shared.jobs().isEmpty { _ = shared }
        ImageGenQueue.shared.resume()
    }

    /// Hears what happens to this surface's renders. Pictures and sketches are decoded where the
    /// queue delivers them, one after another, so the order survives and the window never waits for a
    /// decode.
    private func listen() {
        ImageGenQueue.shared.listen(owner) { [weak self] event in
            let image: CGImage?
            switch event {
            case .landed(let landing): image = Self.stageBitmap(landing.data)
            case .sketched(_, let frame):
                image = ImageLibrary.downsample(frame.bytes, longestSide: 1024)
            default: image = nil
            }
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.hear(event, image: image) }
            }
        }
    }

    private func hear(_ event: ImageGenQueueEvent, image: CGImage?) {
        switch desk.take(event) {
        case .nothing:
            return
        case .changed:
            if case .removed(let job) = event {
                sketches[job.id] = nil
                if StudioPlatform.emptiesSentBrief, desk.giveBack(job) { keepDraftSoon() }
            }
            changed()
        case .progressed, .tile:
            changed(.progress)
        case .sketched(let id):
            guard let image else { return }
            sketches[id] = image
            changed(.sketch)
        case .landed(let picture, let onStage, let left):
            let id = ImageGenExhibit.made(picture).id
            if let image { keep(image, as: id) }
            sketches[event.job.id] = nil
            if picture.isOnlyHere { readVault() }
            if onStage { arriving = id }
            if isShared, FirstPictureSteps.landed(id) { say(FirstPictureWords.firstLanded) }
            MidgarLog.info(
                "studio: a picture landed after \(Int(picture.seconds)) s, \(left) to come",
                category: .ui)
            if left == 0 {
                StudioPlatform.feel(.received)
                refreshLibrary()
            }
            lookAgainIfUnseen()
            changed()
        case .failed(let job, _):
            MidgarLog.error("studio: a render failed: \(job.failure ?? "no reason")", category: .ui)
            sketches[job.id] = nil
            StudioPlatform.feel(.error)
            lookAgainIfUnseen()
            changed()
        }
    }

    /// The machine was asleep when it was last looked at and has just answered, or the other way
    /// round: what the pill says is out of date.
    private func lookAgainIfUnseen() {
        guard sighting?.reachable != true else { return }
        checkMachine(force: true)
    }

    private func wireLibrary() {
        library.onChange = { [weak self] item in self?.changed(.shelf(item)) }
    }

    func watch(_ owner: AnyObject, _ block: @escaping (Change) -> Void) {
        watchers[ObjectIdentifier(owner)] = Watcher(owner: owner, notify: block)
    }

    func unwatch(_ owner: AnyObject) {
        watchers.removeValue(forKey: ObjectIdentifier(owner))
    }

    func changed(_ change: Change = .state) {
        switch change {
        case .state, .shelf: merged = nil
        case .progress, .sketch, .rewrite: break
        }
        watchers = watchers.filter { $0.value.owner != nil }
        for watcher in watchers.values { watcher.notify(change) }
        if change == .state, isShared {
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }

    /// Changes the desk and says so, writing the brief down when the change was to that.
    func revise(brief: Bool = false, _ edit: (inout ImageGenDesk) -> Void) {
        edit(&desk)
        if brief { keepDraftSoon() }
        changed()
    }

    func say(_ words: String, offer: StudioOffer? = nil) { noticeHandler?(words, offer) }

    /// The landed picture has taken its sketch's place.
    func settleArrival() { arriving = nil }

    /// Everything this studio holds is let go of, and its renders go on in the sheet's: a pane closing
    /// is no reason to throw away somebody's card. The shared studio never calls this: its whole job
    /// is to still be holding the picture when somebody opens the surface again.
    func release() {
        ImageGenQueue.shared.leave(owner)
        asking?.cancel()
        rewriter.cancel()
        library.cancel()
        library.onChange = nil
        sketches = [:]
        bitmaps.removeAllObjects()
        watchers = [:]
    }
}

/// What a surface reads.
extension ImageStudio {
    var slot: ImageGenSlot { desk.slot }

    var endpoint: ImageGenEndpoint { desk.slot.endpoint }

    var isShared: Bool { owner == ImageGenQueue.mainOwner }

    /// Whether anything this surface asked for is still on its way.
    var isPainting: Bool { desk.isWaiting }

    /// Whether the last press is still being answered, before anything of it is on its way.
    var isAsking: Bool { asking != nil }

    /// Every studio there is.
    static var everyone: [ImageStudio] { all.allObjects }

    /// Whether the machine is being looked at right now.
    var checking: Bool { looking != nil }

    /// The other studios that keep the same list of what is hidden.
    var others: [ImageStudio] { Self.all.allObjects.filter { $0 !== self && !$0.isStaged } }

    var door: ImageGenDoor {
        isStaged ? ImageGenDoor(endpoint: endpoint, sighting: stagedSighting) : ImageGenDoor.current()
    }

    /// The shelf, worked out once for each change rather than by every surface that asks.
    var entries: [StudioShelfEntry] {
        if let merged { return merged }
        let fresh = StudioShelf.merge(desk: desk, machine: library.items, own: ownPictures)
        merged = fresh
        return fresh
    }

    func entry(_ id: String) -> StudioShelfEntry? { entries.first { $0.id == id } }

    /// The machine's newest picture still on the shelf, held dimmed behind the empty stage.
    var newest: ImageGenExhibit? { entries.lazy.compactMap(\.exhibit).first }

    /// The last look at the machine this studio is pointed at: a staged one when a state was put on
    /// by hand, else whatever the shared store holds for this address: the last true thing, never a
    /// guess, and nothing at all when the answer on file was about some other machine.
    var sighting: ImageGenSighting? {
        if isStaged { return stagedSighting }
        guard let seen = ImageGenStore.lastSeen(), seen.host == endpoint.displayHost else {
            return nil
        }
        return seen
    }

    /// How many renders are out: this studio's own, else whatever the machine said it was running
    /// when last looked at.
    var queueCount: Int {
        let mine = desk.out.count
        return mine > 0 ? mine : sighting?.running ?? 0
    }

    /// The sketch of a render so far. Nil until a frame lands: a server started without previews
    /// sends none, and the stage then says so in words rather than inventing one.
    func sketch(of job: ImageGenJob) -> CGImage? { sketches[job.id] }

    /// Whether the chosen engine's files are known to be missing. Unknown is not a refusal.
    var engineBlocked: Bool {
        guard slot.source == .machine, let sighting, sighting.reachable else { return false }
        return !sighting.available(slot.engine)
    }

    /// Who would write the brief out: the model inside this device, or the person's own.
    var helper: ImageGenHelper? { BriefWriters.shown(inCloud: slot.paintsInCloud) }

    /// How long each painter has been taking.
    var clock: ImageGenClock { isStaged ? .posed(for: slot) : ImageGenQueue.shared.clock }

    /// What the next press should cost, going by what pictures like it have taken here. Nil until one
    /// has been timed.
    func estimate(count: Int) -> String? {
        let ask = desk.ask(slot.promptDraft)
        guard let cost = cost(count: count) else {
            return clock.line(ask, on: painter, count: count)
        }
        return CloudWords.cost(cost.uses, of: cost.left, seconds: cloudSeconds(ask).map { $0 * Double(max(1, count)) })
    }

    /// How long the cloud takes over one like it, as it has been here or else as the server says.
    private func cloudSeconds(_ ask: ImageGenAsk) -> TimeInterval? {
        clock.measured(ask, on: .cloud) ?? slot.cloud.flatMap { slot.cloudModel?.size($0)?.seconds }
    }

    /// The time alone, for a place beside a button that says what the press takes.
    var cloudEstimate: String? {
        guard slot.paintsInCloud else { return nil }
        return cloudSeconds(desk.ask(slot.promptDraft)).map(CloudWords.takes) ?? CloudWords.leaves
    }

    /// The same for a place that is never empty: until one has been timed, the plain fact of where the
    /// work happens.
    var estimateLine: String {
        estimate(count: 1) ?? (slot.paintsOnDevice ? PaintWords.deviceCostLine : ImageGenNotice.costLine)
    }
}

/// The machine.
extension ImageStudio {
    /// Points the studio at the machine the door resolves to. Renders already out are followed on the
    /// machine that has them.
    func adoptDoor() {
        guard Self.pinnedEndpoint == nil, !isStaged, let endpoint = door.endpoint else { return }
        point(at: endpoint)
    }

    func point(at endpoint: ImageGenEndpoint) {
        hasNamedMachine = true
        guard endpoint != slot.endpoint else { return }
        desk.move(to: endpoint)
        refused = nil
        library.cancel()
        library.onChange = nil
        library = ImageLibrary(endpoint: endpoint)
        wireLibrary()
        bitmaps.removeAllObjects()
        loading.removeAll()
        unreadable.forget()
        checkMachine(force: true)
        library.refresh()
        keepDraftSoon()
        changed()
    }

    /// Has the device paint while nobody chose anybody else, and lets go of one that cannot.
    func standOnDevice() {
        let paints =
            !slot.paintsInCloud
            && ImageGenSlot.startsOnDevice(
                chosen: ImageGenStore.choseDevice(), isReady: hasDevice, hasMachine: hasMachine)
        guard paints != slot.onDevice else { return }
        if paints { desk.slot.standOnDevice() } else { desk.slot.onDevice = false }
    }

    /// Asks the machine whether it is there and whether it holds the model files, and files the
    /// answer where every surface can read it. Nothing waits on it: a socket-activated ComfyUI takes
    /// the better part of a minute to wake, and a surface that stared at a spinner for it would be a
    /// surface that lied about what it knows. What a machine answers after the studio has moved on to
    /// another one is not filed, because there is room for one answer and it is about the wrong one.
    func checkMachine(force: Bool = false) {
        let endpoint = slot.endpoint
        guard !isStaged, hasMachine, force || !checked, looking != endpoint else { return }
        checked = true
        looking = endpoint
        changed()
        Task { [weak self] in
            let health = await Task.detached { await ImageGenClient(endpoint: endpoint).health() }
                .value
            guard let self, self.looking == endpoint else { return }
            ImageGenStore.record(ImageGenSighting(endpoint: endpoint, health: health))
            self.looking = nil
            self.changed()
        }
    }

    /// Looks at the machine again: the person asked, because it was asleep when last seen or because
    /// the files were put in place since.
    func recheckMachine() {
        desk.forgetRefusal()
        unreadable.forget()
        checkMachine(force: true)
        refreshLibrary()
        changed()
    }

    /// Asks the machine what it keeps, where there is one.
    func refreshLibrary() {
        guard !isStaged, hasMachine else { return }
        library.refresh()
    }

    /// How the shelf stands. Without a computer there is no folder to wait for.
    var shelfState: ImageLibrary.State { hasMachine ? library.state : .loaded }
}

/// The brief as it was left. Only the sheet's is kept: a pane's goes with the pane.
extension ImageStudio {
    private static let pen = DispatchQueue(label: "tailscode.studio.draft", qos: .utility)

    /// The words changed under somebody's hands. They are written down a moment later and nothing is
    /// redrawn: the box already shows them.
    func rememberDraft(_ words: String) {
        guard words != desk.slot.promptDraft else { return }
        desk.slot.promptDraft = words
        BriefWriters.expect(inCloud: slot.paintsInCloud)
        ImageGenQueue.shared.expect(on: painter)
        keepDraftSoon()
    }

    /// Writes the brief down once whoever is changing it has paused.
    func keepDraftSoon() {
        guard isShared, !isStaged else { return }
        pendingDraft?.invalidate()
        pendingDraft = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            MainThread.call { self?.keepDraft() }
        }
    }

    private func keepDraft() {
        guard pendingDraft != nil else { return }
        pendingDraft?.invalidate()
        pendingDraft = nil
        let desk = self.desk
        Self.pen.async { desk.keepDraft() }
    }

    /// The same without waiting, for an app that is about to go.
    func flushDraft() {
        keepDraft()
        Self.pen.sync {}
    }
}

/// The pictures themselves: what is known about each, and its bytes when somebody needs them.
extension ImageStudio {
    func facts(of exhibit: ImageGenExhibit) -> ImageGenLibraryFacts? {
        guard case .kept(let item) = exhibit else { return nil }
        return library.facts(of: item)
    }

    /// What the stage says it was made from: the words, then the line of facts.
    func caption(of exhibit: ImageGenExhibit) -> (words: String, facts: String) {
        switch exhibit {
        case .made(let picture):
            return (ImageGenFacts.caption(for: picture), ImageGenFacts.line(for: picture))
        case .kept:
            let facts = facts(of: exhibit)
            return (ImageGenFacts.caption(for: facts), ImageGenFacts.line(for: facts))
        }
    }

    /// A picture's own size, where it is known without opening it.
    func shape(of exhibit: ImageGenExhibit) -> (width: Int, height: Int)? {
        let width: Int?
        let height: Int?
        switch exhibit {
        case .made(let picture): (width, height) = (picture.width, picture.height)
        case .kept:
            let known = facts(of: exhibit)
            (width, height) = (known?.width, known?.height)
        }
        guard let width, let height, width > 0, height > 0 else { return nil }
        return (width, height)
    }

    /// Whether a picture can be asked for again. One nobody has read yet may turn out to have no
    /// words, which is said when it is asked rather than guessed before.
    func hasWords(_ exhibit: ImageGenExhibit) -> Bool {
        let facts = facts(of: exhibit)
        if exhibit.isKept, facts == nil { return true }
        return desk.ask(behind: exhibit, facts: facts) != nil
    }

    /// A name to offer the save panel: the words made into a filename, so a folder of these reads as
    /// what they are rather than as a row of timestamps.
    func fileName(of exhibit: ImageGenExhibit) -> String {
        switch exhibit {
        case .made(let picture): return ImageGenFacts.fileName(for: picture)
        case .kept(let item): return ImageGenFacts.fileName(for: item, facts: library.facts(of: item))
        }
    }

    /// The picture a tile or a drag names, whether this session made it or the machine kept it.
    func exhibit(named id: String) -> ImageGenExhibit? {
        slot.pictures.map(ImageGenExhibit.made).first { $0.id == id }
            ?? ownPictures.lazy.map(ImageGenExhibit.made).first { $0.id == id }
            ?? library.item(named: id).map(ImageGenExhibit.kept)
    }

    /// The picture at a path this studio knows, so one handed back from its own folder is started
    /// from where the machine keeps it rather than sent there again.
    func exhibit(atPath path: String) -> ImageGenExhibit? {
        (slot.pictures + ownPictures).first { $0.path == path }.map(ImageGenExhibit.made)
    }

    /// Where this device holds a picture's own bytes, or nil until they have been brought.
    func localPath(of exhibit: ImageGenExhibit) -> String? {
        if case .made(let picture) = exhibit, FileManager.default.fileExists(atPath: picture.path) {
            return picture.path
        }
        return exhibit.item.flatMap(library.originalPath)
    }

    /// The picture as a file on this device, as the machine wrote it: for a save, a drag, a share or the
    /// pasteboard, and never a re-encode of the bitmap a stage was drawn from. One only the machine
    /// has is brought first, which is said while it happens, and so is why it could not be.
    func file(of exhibit: ImageGenExhibit) async -> URL? {
        if let path = localPath(of: exhibit) { return URL(fileURLWithPath: path) }
        let machine = endpoint.shortName
        guard let item = exhibit.item else {
            say(exhibit.isOnlyHere ? CloudWords.gone : ImageGenJobWords.fileGone(machine: machine))
            return nil
        }
        say(ImageGenJobWords.collecting)
        let library = self.library
        switch await library.bring(item) {
        case .success:
            return library.originalPath(of: item).map { URL(fileURLWithPath: $0) }
        case .failure(.refused):
            say(ImageGenJobWords.fileGone(machine: machine))
        case .failure:
            say(ImageGenJobWords.notAnswering(machine: machine))
        }
        return nil
    }

    /// A picture's pixels at the size a stage shows them, or nil while they are being brought, which
    /// asking for them starts.
    func bitmap(for exhibit: ImageGenExhibit) -> CGImage? {
        bitmap(exhibit.id, item: exhibit.item) { self.localPath(of: exhibit) }
    }

    /// The same for one a render starts from.
    func bitmap(for reference: ImageGenReference) -> CGImage? {
        bitmap(reference.id, item: reference.kept) { reference.path }
    }

    private func bitmap(
        _ id: String, item: ImageGenLibraryItem?, path: () -> String?
    ) -> CGImage? {
        if let held = bitmaps.object(forKey: id as NSString) { return held.image }
        guard !unreadable.holds(id), !loading.contains(id) else { return nil }
        loading.insert(id)
        let library = self.library
        let path = path()
        Task { [weak self] in
            let image = await Self.read(path: path, item: item, from: library)
            guard let self, library === self.library else { return }
            self.loading.remove(id)
            if let image { self.keep(image, as: id) } else { self.unreadable.note(id) }
            self.changed()
        }
        return nil
    }

    private static func read(
        path: String?, item: ImageGenLibraryItem?, from library: ImageLibrary
    ) async -> CGImage? {
        if let path, !path.isEmpty,
            let image = await Task.detached(operation: {
                FileManager.default.contents(atPath: path).flatMap { stageBitmap($0) }
            }).value
        {
            return image
        }
        guard let item, case .success(let data) = await library.bring(item) else { return nil }
        return await Task.detached { stageBitmap(data) }.value
    }

    func keep(_ image: CGImage, as id: String) {
        unreadable.forget(id)
        bitmaps.setObject(Bitmap(image), forKey: id as NSString, cost: image.width * image.height * 4)
    }

    /// Whether a picture's own pixels were asked for lately and did not come.
    func isUnreadable(_ exhibit: ImageGenExhibit) -> Bool { unreadable.holds(exhibit.id) }

    /// Lets go of the pixels of a picture that is no more.
    func forget(_ exhibit: ImageGenExhibit) { bitmaps.removeObject(forKey: exhibit.id as NSString) }

    /// Lets a picture that could not be read be asked for again, because somebody has just asked.
    func forgive(_ exhibit: ImageGenExhibit) { unreadable.forget(exhibit.id) }

    /// The shelf's small copy of a picture, for a stage whose own is still coming and for the one held
    /// dimmed behind an invitation.
    func small(for exhibit: ImageGenExhibit) -> CGImage? {
        guard let item = exhibit.item else { return nil }
        if let held = library.cachedThumbnail(of: item) { return held.bitmap }
        let name = "small:" + exhibit.id
        guard !unreadable.holds(name), loading.insert(name).inserted else { return nil }
        let library = self.library
        Task { [weak self] in
            let image = await library.thumbnail(of: item)
            guard let self, library === self.library else { return }
            self.loading.remove(name)
            guard image != nil else { return self.unreadable.note(name) }
            self.changed()
        }
        return nil
    }

    nonisolated static func stageBitmap(_ data: Data) -> CGImage? {
        ImageLibrary.downsample(data, longestSide: StudioPlatform.stageSide)
    }
}

/// The helper that writes a better paragraph for the words.
extension ImageStudio {
    func enhance(_ brief: String, instruction: String? = nil) {
        let words = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !enhancing else { return }
        let previous = instruction == nil ? nil : draft?.written
        let context = slot.rewriteContext(
            aspectChosen: aspectChosen, instruction: instruction, previous: previous)
        rewriter.start(
            brief: words, ask: ImageGenRewriteAsk(brief: words, context: context),
            writers: BriefWriters.now(inCloud: slot.paintsInCloud), on: StudioPlatform.modelPlaces,
            onChange: { [weak self] draft in MainThread.call { self?.follow(draft) } })
        draft = nil
        enhancing = true
        changed(.rewrite)
    }

    private func follow(_ draft: ImageGenRewriteDraft?) {
        enhancing = draft?.isWriting == true
        guard let draft else {
            self.draft = nil
            changed()
            return say(ImageGenRewriteWords.nobodyWrites)
        }
        let growing = self.draft?.isWriting == true && draft.isWriting
        self.draft = draft
        changed(growing ? .rewrite : .state)
    }

    func dismissRewrite() {
        rewriter.cancel()
        enhancing = false
        draft = nil
        changed()
    }

    /// Takes the shape a writer asked for when taking its words, unless the shape was chosen by
    /// hand or this engine has no shape to give.
    func followWriter(aspect: ImageGenAspect?) {
        guard let aspect, !aspectChosen else { return }
        follow(aspect: aspect)
    }

    /// Asks every machine of the person's what it serves, and files the best model where nobody chose
    /// one. A second ask while one is out shares its answer.
    func surveyHelpers(then answer: @escaping @MainActor ([YourModelServer]) -> Void) {
        surveyors.append(answer)
        surveyHelpers()
    }

    func surveyHelpers() {
        guard !surveying else { return }
        surveying = true
        changed()
        let places = StudioPlatform.modelPlaces()
        Task { [weak self] in
            let servers = await Task.detached { await YourModelSurvey.survey(places) }.value
            guard let self else { return }
            self.surveying = false
            self.helperServers = servers
            YourModelStore.adopt(servers)
            self.changed()
            let waiting = self.surveyors
            self.surveyors = []
            for answer in waiting { answer(servers) }
        }
    }

    func setHelper(_ candidate: YourModelCandidate) {
        YourModelStore.chooseForStudio(candidate)
        ImageGenStore.remember(writer: .machine)
        changed()
    }

    /// Has the model inside this device write from now on.
    func writeOnDevice() {
        ImageGenStore.remember(writer: .device)
        changed()
    }

    func toggleHelper() {
        guard let current = YourModelStore.current() else { return }
        YourModelStore.setStudio(!current.enabled)
        changed()
    }
}

extension ImageStudio {
    /// Puts a state on the studio without a machine to make it happen — the road `--open
    /// studio:<state>` takes, because the states between pressing Generate and holding a picture
    /// cannot be reached in a build loop and are exactly the ones worth looking at.
    func stage(
        desk staged: ImageGenDesk, sighting: ImageGenSighting?, sketches drawn: [String: CGImage] = [:],
        bitmaps pictures: [String: CGImage] = [:], library items: ImageLibrary? = nil,
        refused asked: StudioRefused? = nil, rewrite: ImageGenRewriteDraft? = nil, hasMachine: Bool = true,
        device: DeviceStanding? = nil
    ) {
        isStaged = true
        stagesMachine = hasMachine
        self.device = device
        ownPictures = []
        desk = staged
        stagedSighting = sighting
        sketches = drawn
        refused = asked
        arriving = nil
        draft = rewrite
        enhancing = rewrite?.isWriting == true
        if let items {
            library.cancel()
            library.onChange = nil
            library = items
            loading.removeAll()
            wireLibrary()
        }
        for (id, image) in pictures { keep(image, as: id) }
        changed()
    }
}
