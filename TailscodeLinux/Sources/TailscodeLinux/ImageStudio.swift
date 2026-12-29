import CGtkShim
import Foundation
import TailscodeCore

/// One thing that can be done about what a studio has just said, on a button beside the words.
struct StudioRemedy: Sendable {
    let title: String
    let perform: @Sendable () -> Void
}

/// The Studio's image lane, held above whatever is drawing it: the desk, the machine's library and
/// the pictures decoded for either.
///
/// The renders are not its own. The app has one queue, which follows each picture by name until it
/// lands, so closing a surface, quitting or losing the connection leaves every one of them where it
/// was. This is what one surface makes of its share: which of them is on the stage, what the next
/// press would start from, and the pixels for both. The window has one of these for as long as the
/// app runs, and a pane in the grid has its own, so the two never share a prompt; what a closed pane
/// had asked for lands in the window's.
final class ImageStudio: @unchecked Sendable, HelperHost {
    static let didChange = Notification.Name("tailscode.imageStudio.didChange")
    /// A render moved a step and nothing else happened: words and a bar change, and the stage stays
    /// exactly where it is.
    static let progressDidChange = Notification.Name("tailscode.imageStudio.progressDidChange")
    /// A render has a new sketch. A frame changes one paintable, and a surface that rebuilt itself
    /// for each would spend the render on widgets.
    static let sketchDidChange = Notification.Name("tailscode.imageStudio.sketchDidChange")
    /// The helper's paragraph grew and nothing else changed.
    static let rewriteDidChange = Notification.Name("tailscode.imageStudio.rewriteDidChange")

    /// The one the window shows, which is there while nobody is looking.
    static let shared = ImageStudio(endpoint: nil, owner: ImageGenQueue.mainOwner)
    /// The same once anything has asked for it, for whoever must not be the first to.
    nonisolated(unsafe) private(set) static weak var awake: ImageStudio?
    /// Every studio there is, the window's and the panes', for what one of them does to all.
    nonisolated(unsafe) private static var all: [Listed] = []

    private struct Listed { weak var studio: ImageStudio? }

    /// The other studios that keep the same list of what is hidden.
    var others: [ImageStudio] { Self.all.compactMap(\.studio).filter { $0 !== self } }

    private(set) var desk: ImageGenDesk
    var slot: ImageGenSlot { desk.slot }
    var endpoint: ImageGenEndpoint { desk.slot.endpoint }
    /// Every picture the machine keeps, not only the ones made this session, rebuilt whenever the
    /// studio points somewhere else.
    private(set) var library: DrawLibrary
    /// The name the queue knows this surface's renders by.
    let owner: String
    var isShared: Bool { owner == ImageGenQueue.mainOwner }

    let pictures = StudioPictures()
    /// The newest sketch of each render that has sent one, by the job's name.
    private var sketches: [String: UInt] = [:]
    /// The picture that has just landed on the stage and has yet to fade in over its sketch.
    private(set) var arriving: String?
    private var checked = false
    /// The machine being asked whether it is there, while one is.
    private var looking: ImageGenEndpoint?
    private var libraryObserver: NSObjectProtocol?

    /// What was asked for when the machine could not have painted it, for the remedy that sends it
    /// after all.
    var refused: (ask: ImageGenAsk, seeds: [UInt64])?

    /// The rewrite in flight or landed and not yet taken, drawn as a card under the words.
    var draft: ImageGenRewriteDraft?
    let rewriter = ImageGenRewriter(home: { Gtk.onMain($0) })
    var rewriteAnnouncePending = false
    /// Whether the shape was picked by hand in this studio's life. A chosen shape is kept by the
    /// helper; an inherited one is the helper's to improve on.
    var aspectChosen = false
    /// Every machine that answered the last survey and what each serves, for the picker.
    var helperServers: [ImageGenHelperServer] = []
    var surveying = false
    var surveyedAt: Date?

    /// One line for whoever is showing this studio, with what can be done about it when something
    /// can.
    var onNotice: (@Sendable (String, StudioRemedy?) -> Void)?

    /// A machine named for a headless run — `TAILSCODE_IMAGE_ENDPOINT` — so the harness can point
    /// the studio at a stand-in ComfyUI for screenshots and selftests without touching what the
    /// person has filed. Debug builds only; the installed app answers to the door alone.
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

    init(endpoint: ImageGenEndpoint?, owner: String = ImageGenQueue.owner(of: PaneID())) {
        self.owner = owner
        let resolved =
            endpoint ?? Self.pinnedEndpoint ?? ImageGenDoor.current().endpoint
            ?? ImageGenEndpoint(host: "127.0.0.1")
        desk = ImageGenDesk(
            slot: ImageGenSlot(
                endpoint: resolved, engine: ImageGenStore.engine(), aspect: ImageGenStore.aspect(),
                size: ImageGenStore.size(), detail: ImageGenStore.detail()))
        library = DrawLibrary(endpoint: resolved)
        observeLibrary()
        pictures.onChange = { [weak self] in self?.announce() }
        listen()
        Self.all = Self.all.filter { $0.studio != nil } + [Listed(studio: self)]
        if isShared {
            desk.restore()
            Self.awake = self
        } else {
            desk.readHidden()
        }
        desk.join(ImageGenQueue.shared.jobs(of: owner))
    }

    /// Goes on with whatever was being painted when the app was last closed. The window's studio is
    /// only built for it when there is something to follow; otherwise it waits to be opened.
    static func resume() {
        ImageBytes.redraw = StudioPictures.redrawn
        ImageGenUpkeep.begin {
            ForgePosters.prune()
            NotificationPlate.prune()
        }
        if !ImageGenQueue.shared.jobs().isEmpty { _ = shared }
        ImageGenQueue.shared.resume()
    }

    /// Hears what happens to this surface's renders. Pictures and sketches are decoded where the
    /// queue delivers them, one after another, so the order survives and the window never waits for
    /// a decode.
    private func listen() {
        ImageGenQueue.shared.listen(owner) { [weak self] event in
            let bits: UInt
            switch event {
            case .landed(let landing): bits = StudioPictures.decode(landing.data)
            case .sketched(_, let frame): bits = StudioPictures.sketch(frame)
            default: bits = 0
            }
            Gtk.onMain { [weak self] in
                guard let self else { return StudioPictures.drop(bits) }
                self.hear(event, bits: bits)
            }
        }
    }

    private func hear(_ event: ImageGenQueueEvent, bits: UInt) {
        switch desk.take(event) {
        case .nothing:
            StudioPictures.drop(bits)
        case .changed:
            if case .removed(let job) = event { dropSketch(job.id) }
            announce()
        case .progressed, .tile:
            announceProgress()
        case .sketched(let id):
            guard bits != 0 else { return }
            StudioPictures.drop(sketches.updateValue(bits, forKey: id) ?? 0)
            NotificationCenter.default.post(name: Self.sketchDidChange, object: self)
        case .landed(let picture, let onStage, let left):
            let id = ImageGenExhibit.made(picture).id
            pictures.put(id, bits: bits)
            dropSketch(event.job.id)
            if onStage { arriving = id }
            if left == 0 { library.refresh() }
            lookAgainIfUnseen()
            announce()
            if isShared, FirstPictureSteps.landed(id) { say(FirstPictureWords.firstLanded) }
        case .failed(let job, _):
            dropSketch(job.id)
            lookAgainIfUnseen()
            announce()
        }
    }

    /// The machine was asleep when it was last looked at and has just answered, or the other way
    /// round: what the pill says is out of date.
    private func lookAgainIfUnseen() {
        guard sighting?.reachable != true else { return }
        checked = false
        checkMachine()
    }

    /// A listing that lands, a thumbnail that decodes or a file's facts that come back are all
    /// the library's own news — forwarded as this studio's, so every surface already watching
    /// ``ImageStudio/didChange`` redraws the shelf without watching a second notification. Only
    /// this studio's own library: a slot in the grid and the window each hold one for the same
    /// machine, and a studio that listened to both redrew twice for every thumbnail. The match is
    /// made by hand rather than through the observer's `object:` filter, which on this Foundation
    /// never matches a sender that is not an NSObject and so silently delivered nothing.
    private func observeLibrary() {
        if let libraryObserver { NotificationCenter.default.removeObserver(libraryObserver) }
        libraryObserver = NotificationCenter.default.addObserver(
            forName: DrawLibrary.didChange, object: nil, queue: nil
        ) { [weak self] note in
            guard let self, let sender = note.object as AnyObject?, sender === self.library else {
                return
            }
            self.announce()
        }
    }

    /// Changes the desk and says so, writing the brief down when the change was to that.
    func revise(brief: Bool = false, _ edit: (inout ImageGenDesk) -> Void) {
        edit(&desk)
        if brief { keepDraftSoon() }
        announce()
    }

    /// Whether anything this surface asked for is still on its way.
    var isPainting: Bool { desk.isWaiting }

    /// How many renders are out: this studio's own, else whatever the machine said it was running
    /// when last looked at.
    var queueCount: Int {
        let mine = desk.out.count
        return mine > 0 ? mine : sighting?.running ?? 0
    }

    /// The sketch of a render so far, or zero while the machine has sent none: a server started
    /// without previews sends none.
    func sketch(of job: ImageGenJob) -> UInt { sketches[job.id] ?? 0 }

    var isSketching: Bool { !sketches.isEmpty }

    private func dropSketch(_ id: String) {
        StudioPictures.drop(sketches.removeValue(forKey: id) ?? 0)
    }

    /// The landed picture has taken its sketch's place.
    func settleArrival() { arriving = nil }

    /// Points the studio at the machine the door resolves to. Renders already out are followed on
    /// the machine that has them.
    func adoptDoor() {
        guard Self.pinnedEndpoint == nil, let endpoint = ImageGenDoor.current().endpoint else {
            return
        }
        point(at: endpoint)
    }

    func point(at endpoint: ImageGenEndpoint) {
        guard endpoint != slot.endpoint else { return }
        desk.move(to: endpoint)
        refused = nil
        library.release()
        library = DrawLibrary(endpoint: endpoint)
        observeLibrary()
        pictures.clear()
        checked = false
        checkMachine()
        library.refresh()
        keepDraftSoon()
        announce()
    }

    /// Asks the machine whether it is there and whether it holds the model files, and files the
    /// answer where every surface can read it. Nothing waits on it: a socket-activated ComfyUI
    /// takes the better part of a minute to wake, and a surface that stared at a spinner for it
    /// would be a surface that lied about what it knows. What a machine answers after the studio has
    /// moved on to another one is not filed, because there is room for one answer and it is about the
    /// wrong one.
    func checkMachine() {
        let endpoint = slot.endpoint
        guard !checked, looking != endpoint else { return }
        checked = true
        looking = endpoint
        Task.detached { [weak self] in
            let health = await ImageGenClient(endpoint: endpoint).health()
            Gtk.onMain { [weak self] in
                guard let self, self.looking == endpoint else { return }
                self.looking = nil
                ImageGenStore.record(ImageGenSighting(endpoint: endpoint, health: health))
            }
        }
    }

    /// What the machine this studio paints on last answered — the last true thing, never a guess,
    /// and nothing at all when the answer on file was about some other machine.
    var sighting: ImageGenSighting? {
        guard let seen = ImageGenStore.lastSeen(), seen.host == slot.endpoint.displayHost else {
            return nil
        }
        return seen
    }

    /// Looks at the machine again: the person asked, because it was asleep when last seen or
    /// because the files were put in place since.
    func recheckMachine() {
        checked = false
        desk.forgetRefusal()
        pictures.forgive()
        checkMachine()
        library.refresh()
        announce()
    }

    private var draftPending = false
    private static let pen = DispatchQueue(label: "tailscode.studio.draft", qos: .utility)

    /// The words changed under somebody's hands. They are written down a moment later and nothing is
    /// redrawn: the box already shows them.
    func setWords(_ words: String) {
        guard words != desk.slot.promptDraft else { return }
        desk.slot.promptDraft = words
        keepDraftSoon()
    }

    /// Writes the brief down once whoever is changing it has paused. Only the window's: a pane's
    /// goes with the pane.
    func keepDraftSoon() {
        guard isShared, !draftPending else { return }
        draftPending = true
        Gtk.after(800) { [weak self] in Gtk.onMain { [weak self] in self?.keepDraft() } }
    }

    private func keepDraft() {
        guard draftPending else { return }
        draftPending = false
        let desk = self.desk
        Self.pen.async { desk.keepDraft() }
    }

    /// The same without waiting, for an app that is about to go.
    func flushDraft() {
        keepDraft()
        Self.pen.sync {}
    }

    func rememberChoices() {
        ImageGenStore.remember(engine: slot.engine, aspect: slot.aspect)
        ImageGenStore.remember(size: slot.size, detail: slot.detail)
        SettingsFile.capture()
    }

    func say(_ words: String, remedy: StudioRemedy? = nil) { onNotice?(words, remedy) }

    /// Every surface watching this studio rebuilds on a change, so changes are announced once
    /// per short beat rather than once each: a render's socket speaks several times a second, and
    /// a rebuild per frame sat above the frame clock and painted nothing until the picture landed.
    private var announcePending = false
    private static let announceBeat: UInt32 = 80

    func announce() {
        Gtk.onMain { [weak self] in
            guard let self, !self.announcePending else { return }
            self.announcePending = true
            Gtk.after(Self.announceBeat) { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.announcePending = false
                    NotificationCenter.default.post(name: Self.didChange, object: self)
                }
            }
        }
    }

    private var progressAnnouncePending = false

    private func announceProgress() {
        guard !progressAnnouncePending else { return }
        progressAnnouncePending = true
        Gtk.after(Self.announceBeat) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.progressAnnouncePending = false
                NotificationCenter.default.post(name: Self.progressDidChange, object: self)
            }
        }
    }

    /// One line for the headless driver: what the stage is about, the chips, what is on its way and
    /// what is held.
    var summary: String {
        let phase: String
        let prompt: String
        switch desk.stage {
        case .empty: (phase, prompt) = ("asking", "-")
        case .showing(let exhibit): (phase, prompt) = ("composing", caption(of: exhibit))
        case .making(let job, _): (phase, prompt) = ("painting", job.ask.prompt)
        case .failed(let job, _): (phase, prompt) = ("failed", job.ask.prompt)
        }
        let reason = desk.refusal ?? desk.watched?.failure ?? "-"
        let libraryPart = library.failure != nil ? "error" : "\(library.items.count)"
        return
            "image \(desk.refusal == nil ? phase : "refused") engine=\(slot.engine.rawValue) aspect=\(slot.aspect.rawValue) mode=\(slot.mode.rawValue) prompt=\(prompt.isEmpty ? "-" : prompt) tiles=\(slot.pictures.count) out=\(desk.out.count) unseen=\(desk.unseen.count) hidden=\(desk.hiddenCount) held=\(pictures.summary) reason=\(reason) library=\(libraryPart)"
    }

    /// A pane closing gives its renders to the window's studio and lets go of everything it decoded.
    /// The shared one never does: its whole job is to still be holding the picture when somebody
    /// opens the surface again.
    func release() {
        ImageGenQueue.shared.leave(owner)
        rewriter.cancel()
        dropSketches()
        pictures.clear()
        library.release()
        if let libraryObserver { NotificationCenter.default.removeObserver(libraryObserver) }
        libraryObserver = nil
    }

    private func dropSketches() {
        for bits in sketches.values { StudioPictures.drop(bits) }
        sketches = [:]
    }

    /// A sketch that lands after ``release()`` still decodes into this studio; whatever it left is
    /// let go of with the studio rather than kept for good.
    deinit { dropSketches() }
}
