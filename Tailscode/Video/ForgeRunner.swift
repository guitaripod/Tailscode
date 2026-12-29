import MidgarCore
import TailscodeCore
import UIKit

/// The render, kept above whatever happens to be drawing it.
///
/// A clip is minutes of another machine's card and a phone is a thing people put in their pocket
/// halfway through, so the socket, the job and the board it draws as live here rather than inside a
/// view controller: backing out of the surface and coming back finds the same render exactly where
/// it was, and the salvage loop in `ForgeClient` keeps following it while the screen is locked.
///
/// Nothing here decides a word. Every sentence on screen is `ForgeJob`'s or `ForgeBoard`'s; this
/// class only feeds them what arrived and says when something changed.
@MainActor
final class ForgeRunner {
    static let shared = ForgeRunner()

    /// Posted whenever the board restated itself — a frame off the socket, a probe landing, a
    /// setting walked. Surfaces redraw from `board` and nothing else.
    static let didChange = Notification.Name("tailscode.forge.runner.didChange")

    private(set) var board: ForgeBoard
    /// Clips the renderer no longer has. Asked once, when somebody tries to play one, and kept so
    /// the row can say the file is gone rather than failing the same way on every tap.
    private(set) var missingClips: Set<String> = []

    /// One client id for the life of the process. The POST and the websocket must carry the same
    /// one or the server delivers this render's frames to somebody else's socket and the job looks
    /// like it hung.
    private let clientID = UUID().uuidString
    private var renderTask: Task<Void, Never>?
    /// The clip that landed and has already been put in front of somebody. A clip is presented
    /// once, to whichever surface is up when it lands or the first one to open after: a surface
    /// that is built afresh each time it is shown would otherwise take last night's clip back onto
    /// its stage, sound and all, every time it opened.
    private var presented: ForgeAsset?
    /// Whether the person has been shown why the last render broke. A failure is news until it is
    /// read, so the way in to video keeps wearing it until the surface has put the card on screen.
    private var acknowledgedFailure = false
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    /// The machine the render on the board was submitted to, held for as long as that render is the
    /// one being shown. The address is a setting somebody can change while a card is busy, and an
    /// interrupt sent to whatever the board points at now stops a stranger's work while this render
    /// carries on unwatched — so the client that submitted is the one that stops it.
    private var renderClient: ForgeClient?
    /// Which render is the current one. A task that ends after another has begun must not fold a
    /// stale snapshot into the board, clear a handle it no longer owns, or file a receipt for a
    /// render nobody is watching — and a task cannot compare itself against that handle from the
    /// inside, so each one carries the number its start claimed.
    private var renderTicket = 0
    private var probeTask: Task<Void, Never>?
    private var guess: MediaEndpointPlan.Choice?
    private var homeProfile: String?
    /// Whether a rewrite of the words is out right now. The Enhance control says so and the box
    /// stays the person's to edit while it runs.
    private(set) var enhancing = false
    private var typing: Task<Void, Never>?
    /// Whether the board was put into a named state by hand rather than by a machine. A staged
    /// board is a photograph of a state, and a real probe landing on top of it would replace the
    /// state being photographed with whatever this device can reach.
    private(set) var isStaged = false
    #if DEBUG
        /// A clip this device wrote for a staged board, standing in for the file a renderer would
        /// have on its own disk. Never set on a board any machine produced.
        private var stagedClip: URL?
    #endif

    private init() {
        board = ForgeBoard(
            recipe: ForgeStore.recipe(), endpoint: ForgeStore.endpoint(),
            rendererName: ForgeStore.label(for: ForgeStore.endpoint()))
        board.filled(history: ForgeStore.history())
        board.learned(ForgeStore.clock())
        if let endpoint = ForgeStore.endpoint() {
            board.point(at: endpoint, named: ForgeStore.label(for: endpoint))
        }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.recover() }
        }
        Task { [weak self] in self?.recover() }
    }

    var endpoint: ForgeEndpoint? { board.endpoint }

    /// The machine the render on the board went to, which the setting may have moved on from.
    var renderedOn: ForgeEndpoint? { renderClient?.endpoint ?? board.endpoint }

    var isRendering: Bool { board.isBusy }

    /// The renderer as something to talk to, rebuilt per call because the address is a setting
    /// somebody can change between two renders. The client id is not — see above.
    private var client: ForgeClient? {
        guard let endpoint = board.endpoint else { return nil }
        return ForgeClient(endpoint: endpoint, clientID: clientID)
    }

    // MARK: - The machine

    func point(at endpoint: ForgeEndpoint?) {
        ForgeStore.remember(endpoint)
        board.point(at: endpoint, named: ForgeStore.label(for: endpoint))
        announce()
        probe()
    }

    /// Points renders at a machine the setup settled on, and files it among the ones this device
    /// has used so the second time is a tap rather than an address somebody has to look up again.
    func use(_ renderer: ForgeRenderer) {
        file(renderer)
        board.point(at: renderer.endpoint, named: renderer.name ?? renderer.endpoint.shortName)
        announce()
        probe()
    }

    /// Drops a machine from the list this device offers back. Core drops the endpoint with it when
    /// it was the one in use, so the board is re-pointed at whatever the store still holds rather
    /// than at an address nobody wants offered.
    func forgetRenderer(_ id: String) {
        ForgeStore.forgetRenderer(id)
        board.point(at: ForgeStore.endpoint(), named: ForgeStore.label(for: ForgeStore.endpoint()))
        announce()
        probe()
    }

    /// Asks the port whether anything is there. Deliberately a TCP connect rather than a request:
    /// the box is socket-activated, so "listening" is the only thing that can be known cheaply and
    /// "ready" is a different question that the first render pays for either way.
    func probe(force: Bool = true) {
        guard let endpoint = board.endpoint, !isStaged else { return }
        probeTask?.cancel()
        board.checking()
        announce()
        probeTask = Task { [weak self] in
            let verdict = await MediaReadiness.shared.verdict(for: endpoint, force: force)
            guard let self, !Task.isCancelled else { return }
            self.board.assessed(verdict)
            self.keepGuess(if: verdict)
            self.announce()
            if let wait = verdict.recheck { self.recheck(after: wait, endpoint: endpoint) }
        }
    }

    /// A ComfyUI that is still loading is asked again in a few seconds until it answers or the
    /// board is pointed elsewhere.
    private func recheck(after seconds: TimeInterval, endpoint: ForgeEndpoint) {
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard let self, self.board.endpoint == endpoint, !self.board.isBusy else { return }
            self.probe()
        }
    }

    /// What a surface about to be shown owes the reader: a renderer guessed from the server's own
    /// address when none is filed, and the machine asked again unless a recent answer is held.
    func prepare() {
        suggest()
        guard !board.isBusy, board.endpoint != nil else { return }
        probe(force: false)
    }

    /// The renderer before anybody has said where it is: the machine the agent runs on, on the
    /// port ComfyUI answers on, asked silently and filed against that server only once it answers.
    func suggest() {
        let profiles = ConnectionController.shared.profiles
        guard let choice = MediaEndpointPlan.choose(
            profiles: profiles, preferring: ConnectionController.shared.activeProfileID)
        else { return }
        homeProfile = choice.profileID
        guard board.endpoint == nil, !board.isBusy, !isStaged else { return }
        guess = choice
        board.point(at: choice.endpoint)
        announce()
        probe()
    }

    /// A renderer somebody chose, filed against the server it belongs to as well as on this device.
    func file(_ renderer: ForgeRenderer) {
        if let homeProfile {
            ForgeStore.remember(renderer, forProfile: homeProfile)
        } else {
            ForgeStore.remember(renderer)
        }
        guess = nil
    }

    private func keepGuess(if verdict: MediaVerdict) {
        guard let guess, guess.endpoint == verdict.endpoint, MediaEndpointPlan.confirms(verdict) else {
            return
        }
        file(guess.renderer)
    }

    // MARK: - The render

    /// Starts the render the board is currently describing and folds every snapshot the stream
    /// yields back into it. The stream always ends on a terminal phase, so nothing here has to
    /// invent a timeout.
    func render(_ recipe: ForgeRecipe) {
        guard renderTask == nil, let client, SteerGate.steer({ [weak self] in self?.render(recipe) }) else { return }
        ForgeStore.remember(recipe)
        MidgarLog.info(
            "forge render \(recipe.size.label) \(recipe.seconds)s seed=\(recipe.seed)",
            category: .ui
        )
        renderClient = client
        renderTicket += 1
        let ticket = renderTicket
        let expecting = board.clock.estimate(recipe)
        holdBackground()
        renderTask = Task { [weak self] in
            for await job in client.render(recipe, expecting: expecting) {
                guard let self else { return }
                self.saw(job, from: ticket, on: client)
            }
            self?.settle(ticket)
        }
    }

    /// A render the app lost track of — it was closed, killed or reinstalled while the machine
    /// carried on — picked up again by the id it was filed under. Whatever became of it while
    /// nobody watched is told the way a render started here is: still running, finished and filed,
    /// failed in the machine's own words, or forgotten by a restart of the machine. Asked at launch
    /// and whenever the app comes forward with nothing out, because the answer can arrive while the
    /// app is asleep and the next look is the first chance to hear it.
    func recover() {
        guard renderTask == nil, !isStaged, let pending = ForgeStore.pending() else { return }
        let client = ForgeClient(endpoint: pending.endpoint, clientID: pending.clientID)
        renderClient = client
        renderTicket += 1
        let ticket = renderTicket
        let expecting = board.clock.estimate(pending.recipe)
        MidgarLog.info(
            "forge recovering render prompt=\(pending.promptID) confirmed=\(pending.confirmed)", category: .ui)
        holdBackground()
        renderTask = Task { [weak self] in
            if let stream = await client.recover(pending, expecting: expecting) {
                for await job in stream {
                    guard let self else { return }
                    self.saw(job, from: ticket, on: client)
                }
            }
            self?.settle(ticket)
        }
    }

    /// iOS ran the app again while a clip may still be out: whatever follows it is given the time to hear
    /// how it stands.
    func wake() {
        guard renderTask != nil else { return recover() }
        holdBackground()
    }

    /// A snapshot, taken only from the render the board is showing. One from a render that was
    /// stopped is dropped rather than drawn — it would put a machine's account of abandoned work
    /// back over the terminal state the stop already wrote — except that a clip which did land is a
    /// clip, and goes on the shelf without touching what the board says. A render that ended is
    /// filed here, in the same breath as the board hears of it, so the shelf already holds the
    /// clip by the time a surface asks which one just landed.
    private func saw(_ job: ForgeJob, from ticket: Int, on client: ForgeClient) {
        guard renderTicket == ticket else {
            if job.asset != nil, let entry = ForgeEntry(job: job, endpoint: client.endpoint) {
                fileLate(entry)
            }
            return
        }
        board.saw(job)
        if case .failed = job.phase {
        } else {
            acknowledgedFailure = false
        }
        if job.isFinished, ForgeStore.record(job, on: client.endpoint) != nil {
            if let clock = board.learn(from: job) { ForgeStore.remember(clock: clock) }
            board.filled(history: ForgeStore.history())
        }
        announce()
    }

    /// A clip that landed after the person stopped waiting for it. It stays on the shelf and
    /// nothing else moves: they asked for it to stop, and a clip taking the stage back would be the
    /// machine answering a question that was withdrawn.
    private func fileLate(_ entry: ForgeEntry) {
        ForgeStore.record(entry)
        board.filled(history: ForgeStore.history())
        announce()
    }

    /// Stops what is running, on the machine that is running it and on this device.
    ///
    /// The stop goes to the render's own renderer rather than to whatever the setting names now,
    /// and names the job: the machine is shared, and a job still waiting its turn has nothing
    /// running to interrupt. A job caught in its last seconds answers with its clip, which is filed
    /// rather than thrown away. The job is put into its stopped state here so the surface says so
    /// even if the socket never answers again.
    func stop() {
        guard board.isBusy else { return }
        let handle = board.job.handle
        let recipe = board.job.recipe
        if let renderer = renderClient, let handle {
            Task { [weak self] in
                guard case .finished(let asset)? = await renderer.cancel(handle) else { return }
                self?.fileLate(
                    ForgeEntry(id: handle, recipe: recipe, asset: asset, endpoint: renderer.endpoint))
            }
        }
        renderTask?.cancel()
        renderTask = nil
        renderTicket += 1
        releaseBackground()
        ForgeStore.clearPending(handle)
        var job = board.job
        job.cancelled()
        board.saw(job)
        Theme.Haptics.warning()
        announce()
    }

    /// The stream is over: says how it went. `StudioNotices` tells whoever is away.
    private func settle(_ ticket: Int) {
        guard renderTicket == ticket else { return }
        renderTask = nil
        releaseBackground()
        switch board.job.phase {
        case .done: StudioPlatform.feel(.received)
        case .failed: StudioPlatform.feel(.error)
        case .drafting, .submitting, .queued, .running, .cancelled: break
        }
        announce()
    }

    /// Keeps the process alive for the little while the system allows after the app goes behind
    /// something, so a render that finishes in that time is heard and filed rather than found later.
    private func holdBackground() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "ForgeRunner.watch") {
            [weak self] in
            MainActor.assumeIsolated { self?.releaseBackground() }
        }
    }

    private func releaseBackground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    // MARK: - The files

    /// Which machine to ask about a kept clip: the one that wrote it. A renderer numbers its own
    /// files and the setting can be pointed somewhere else any time after, and the machine that
    /// replaced it has either never heard of `forge_00007.mp4` or has a different clip by that
    /// name. A receipt filed before machines were recorded is asked of the one in force now.
    func client(for entry: ForgeEntry) -> ForgeClient? {
        guard let endpoint = entry.endpoint ?? board.endpoint else { return nil }
        return ForgeClient(endpoint: endpoint)
    }

    /// Where to point a player, confirmed before it is pointed there. A clip whose file has been
    /// cleaned up off the renderer answers 404, and a video player reports that in words about
    /// nothing a person can act on — so the ask happens here and the row gets to say it is gone.
    func locate(_ entry: ForgeEntry) async throws -> URL {
        #if DEBUG
            if let stagedClip { return stagedClip }
        #endif
        guard let asset = entry.asset, let renderer = client(for: entry) else {
            throw ForgeFailure.unconfigured
        }
        do {
            let url = try await renderer.locate(asset)
            if missingClips.remove(entry.id) != nil { announce() }
            return url
        } catch ForgeFailure.missingFile(let host) {
            if missingClips.insert(entry.id).inserted { announce() }
            throw ForgeFailure.missingFile(host)
        }
    }

    /// The file the renderer wrote, brought to this device for the places a URL is not enough —
    /// the photo library, a share sheet. Never a re-encode of what a preview happened to decode.
    func export(_ entry: ForgeEntry) async throws -> URL {
        guard let renderer = client(for: entry) else { throw ForgeFailure.unconfigured }
        return try await StudioClipFiles.file(of: entry, from: renderer.endpoint)
    }

    func isMissing(_ entry: ForgeEntry) -> Bool { missingClips.contains(entry.id) }

    /// The clip that has landed and not yet been shown to anybody, if there is one.
    var unpresented: ForgeAsset? {
        guard let asset = board.job.asset, asset != presented else { return nil }
        return asset
    }

    func present(_ asset: ForgeAsset) {
        guard presented != asset else { return }
        presented = asset
        announceNextTurn()
    }

    /// The failure card is on screen, so the render's ending has been read.
    func acknowledgeFailure() {
        guard !acknowledgedFailure, case .failed = board.job.phase else { return }
        acknowledgedFailure = true
        announceNextTurn()
    }

    /// How the render's light reads now: what is out, and an ending only until it has been seen.
    var light: ForgeLight { ForgeLight.read(job: board.job, seen: outcomeSeen) }

    private var outcomeSeen: Bool {
        switch board.job.phase {
        case .done: return unpresented == nil
        case .failed: return acknowledgedFailure
        case .drafting, .submitting, .queued, .running, .cancelled: return true
        }
    }

    // MARK: - The board

    func activate(_ row: ForgeRow) -> ForgeAction? {
        let action = board.activate(row)
        if action == nil { remember() }
        announce()
        return action
    }

    func begin() -> ForgeAction? {
        let action = board.begin()
        announce()
        return action
    }

    func pick(_ field: ForgeField, id: String) {
        board.pick(field, id: id)
        remember()
        announce()
    }

    func describe(_ words: String) {
        board.describe(words)
        BriefWriters.expect(inCloud: false)
        keepDraft()
        announceOnceTypingRests()
    }

    func avoid(_ words: String) {
        board.avoid(words)
        remember()
        announce()
    }

    func hear(_ words: String) {
        board.hear(words)
        remember()
        announce()
    }

    func reuse(_ entry: ForgeEntry) {
        board.reuse(entry)
        remember()
        announce()
    }

    /// The small model that writes the caption, shared with the image studio: one helper on this
    /// device, filed once, offered in both places.
    var helper: ImageGenHelper? { BriefWriters.shown(inCloud: false) }

    /// Asks the helper to write the words out as the caption of the clip. The answer carries the
    /// paragraph and the shape it asked for; the caller decides what to do with both, because the
    /// words belong to whoever typed them. The helper is told the clip's own length, whether it
    /// opens on a picture, the shape if one was chosen, the sound and the avoid list.
    func enhance(
        _ brief: String, completion: @escaping @MainActor @Sendable (StudioWriter.Written) -> Void
    ) {
        guard !enhancing else { return }
        enhancing = true
        announce()
        write(brief) { [weak self] written in
            self?.enhancing = false
            self?.announce()
            completion(written)
        }
    }

    /// The same for somebody who is not the clips' page, which goes on being able to ask.
    func write(_ brief: String, completion: @escaping @MainActor @Sendable (StudioWriter.Written) -> Void) {
        let context = ForgeRewriteContext(recipe: board.recipe, sizeChosen: board.sizeChosen)
        StudioWriter.write(
            brief, as: context.ask(brief), by: BriefWriters.now(inCloud: false),
            near: board.endpoint.map { ImageGenEndpoint(sharing: $0) },
            completion: completion)
    }

    /// Takes the shape a writer asked for when taking its words, unless the size was chosen by
    /// hand: followed, but never counted as a choice.
    func followWriter(aspect: ImageGenAspect?) {
        guard let aspect else { return }
        board.follow(size: ForgeSize.following(aspect))
        remember()
        announce()
    }

    /// Opens the next clip on a picture, or on nothing. The shape of the picture is read off the
    /// file when it is one on this device, so a photograph is not cropped to a frame it never had
    /// unless somebody chose a size by hand.
    func start(from frame: ForgeFrame?, width: Int? = nil, height: Int? = nil) {
        var shape: (width: Int, height: Int)?
        if width == nil, case .file(let path) = frame { shape = StudioShapes.pixelSize(ofFileAt: path) }
        board.start(
            from: frame, pictureWidth: width ?? shape?.width, pictureHeight: height ?? shape?.height)
        remember()
        announce()
    }

    /// Opens the next clip on a picture from the image studio, whose words come along when nothing
    /// has been written yet.
    func open(_ opening: ForgeOpening) {
        var opening = opening
        if opening.width == nil, case .file(let path) = opening.frame,
            let shape = StudioShapes.pixelSize(ofFileAt: path)
        {
            opening.width = shape.width
            opening.height = shape.height
        }
        board.open(on: opening)
        remember()
        announce()
    }

    /// Continues a clip already made: the next render opens where that one ended, with the same
    /// words to edit into what happens next.
    func extend(_ entry: ForgeEntry) {
        board.extend(entry)
        remember()
        announce()
    }

    /// Takes a clip off the shelf. Its file stays on the machine, so it can be put back.
    func takeOff(_ entry: ForgeEntry) {
        if !isStaged { ForgeStore.remove(entry.id) }
        missingClips.remove(entry.id)
        board.takeOff(entry)
        announce()
    }

    func putBack(_ entry: ForgeEntry) {
        if !isStaged { ForgeStore.putBack(entry) }
        board.putBack(entry)
        announce()
    }

    /// Writes down what the next clip is made from: its settings for every one after it, and its
    /// words until a machine has them.
    private func remember() {
        guard !isStaged else { return }
        ForgeStore.remember(board.recipe)
        keepDraft()
    }

    private func keepDraft() {
        guard !isStaged else { return }
        ForgeStore.keepDraft(board.recipe)
    }

    /// The words change on every key and every surface told of a change draws itself whole, so they are
    /// told once the typing rests.
    private func announceOnceTypingRests() {
        typing?.cancel()
        typing = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.announce()
        }
    }

    private func announce() {
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// For a change made while an observer is being told of another one: the surface that is
    /// redrawing must not be asked to redraw from inside itself.
    private func announceNextTurn() {
        Task { @MainActor [weak self] in self?.announce() }
    }
}

#if DEBUG
    extension ForgeRunner {
        /// Puts the board into one named state without a renderer on the other end, so every face
        /// this surface has can be photographed on a simulator. `TAILSCODE_VIDEO_STATE` names one.
        func stage(_ state: String) {
            isStaged = true
            presented = nil
            acknowledgedFailure = false
            let recipe = ForgeRecipe(
                prompt: "a cat asleep on a warm tiled roof, late afternoon light",
                negative: "blurry, jitter", width: 1280, height: 704, seconds: 5, fps: 24,
                seed: 481_723)
            let asset = ForgeAsset(filename: "forge_00007.mp4", subfolder: "video", type: "output")
            board = ForgeBoard(recipe: recipe, endpoint: ForgeEndpoint(host: "arch"))
            board.filled(history: state == "empty" ? [] : Self.stagedHistory(recipe))
            hangStagedPosters()
            switch state {
            case "unconfigured":
                board = ForgeBoard(recipe: ForgeRecipe(), endpoint: nil)
                board.filled(history: [])
            case "checking":
                board.point(at: ForgeEndpoint(host: "arch"))
            case "down":
                board.reached(.timedOut)
            case "waking":
                board.reached(.listening)
                board.saw(Self.stagedJob(recipe) { $0.submitting() })
            case "queued":
                board.reached(.listening)
                board.saw(
                    Self.stagedJob(recipe) {
                        $0.submitting()
                        $0.accepted(promptID: "p", queued: 2)
                    })
            case "running":
                board.reached(.listening)
                board.saw(
                    Self.stagedJob(recipe) {
                        $0.submitting(at: Date().addingTimeInterval(-74))
                        $0.accepted(promptID: "p")
                        $0.saw(.progressed("p", census: ForgeCensus(finished: 17, total: 28, running: "pass2")))
                        $0.saw(.sampling("p", node: "pass2", step: 3, steps: 4))
                        $0.saw(.sketched(Self.stagedSketch()))
                    })
            case "whole":
                board.reached(.listening)
                Task { await stageWhole(recipe, asset) }
            case "saving":
                board.reached(.listening)
                board.saw(
                    Self.stagedJob(recipe) {
                        $0.submitting(at: Date().addingTimeInterval(-96))
                        $0.accepted(promptID: "p")
                        $0.saw(.finished("p"))
                    })
            case "done":
                board.reached(.listening)
                deliver(recipe, asset)
            case "failed":
                board.reached(.listening)
                board.saw(
                    Self.stagedJob(recipe) {
                        $0.submitting(at: Date().addingTimeInterval(-11))
                        $0.accepted(promptID: "p")
                        $0.saw(
                            .read(frame: [
                                "type": "execution_error",
                                "data": ["prompt_id": "p", "exception_message": "CUDA out of memory"],
                            ]))
                    })
            case "stopped":
                board.reached(.listening)
                board.saw(
                    Self.stagedJob(recipe) {
                        $0.submitting(at: Date().addingTimeInterval(-31))
                        $0.accepted(promptID: "p")
                        $0.saw(.interrupted("p"))
                    })
            default:
                board.reached(.listening)
            }
            announce()
        }

        /// A render from being sent to its clip, in about twelve seconds, with a machine on the other end or not:
        /// what is seen of it is measured on a device this way.
        private func stageWhole(_ recipe: ForgeRecipe, _ asset: ForgeAsset) async {
            let began = Date(), steps = 20, sketch = Self.stagedSketch()
            for step in -4...steps + 1 {
                board.saw(
                    Self.stagedJob(recipe) {
                        $0.submitting(at: began)
                        guard step > -3 else { return }
                        $0.accepted(promptID: "p", queued: step < -1 ? 1 : 0)
                        guard step > 0 else { return }
                        $0.saw(.sampling("p", node: "pass2", step: min(step, steps), steps: steps))
                        $0.saw(.sketched(sketch))
                        if step > steps { $0.saw(.finished("p")) }
                    })
                announce()
                try? await Task.sleep(for: .milliseconds(step < 1 ? 700 : 400))
            }
            deliver(recipe, asset)
        }

        /// A gradient standing in for the machine's sketch of the first frame, so the stage can be
        /// photographed drawing one without a renderer on the other end.
        private static func stagedSketch() -> ImageGenPreviewFrame {
            if let art = ForgeStagedArt.image(named: "cat-roof") {
                let sketch = ForgeStagedArt.scaled(
                    ForgeStagedArt.cropped(art, toAspect: 1280.0 / 704.0), toWidth: 256)
                return ImageGenPreviewFrame(
                    encoding: .jpeg, bytes: sketch.jpegData(compressionQuality: 0.6) ?? Data())
            }
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 192, height: 108))
            let image = renderer.image { context in
                let colors = [UIColor.systemOrange.cgColor, UIColor.systemIndigo.cgColor]
                let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                    locations: [0, 1])!
                context.cgContext.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: 192, y: 108), options: [])
            }
            return ImageGenPreviewFrame(encoding: .jpeg, bytes: image.jpegData(compressionQuality: 0.6) ?? Data())
        }

        /// Puts each staged clip's own picture where its poster would have been read from, because
        /// the renderer a staged board names is not there to be asked for a first frame.
        private func hangStagedPosters() {
            guard ForgeStagedArt.isOn else { return }
            for (entry, shelved) in zip(board.history, ForgeStagedArt.shelf) {
                guard let key = ClipPosters.key(entry, fallback: board.endpoint), let name = shelved.art,
                    let art = ForgeStagedArt.image(named: name)
                else { continue }
                ClipPosters.hang(ForgeStagedArt.scaled(art, toWidth: 240), key: key)
            }
        }

        /// A picture file on this device, for a staged start-from.
        static func stagedPicture() -> ForgeFrame? {
            if let art = ForgeStagedArt.image(named: "cat-roof"),
                let data = ForgeStagedArt.scaled(art, toWidth: 900).pngData(),
                let path = ImageGenFiles.stage(data, named: "staged.png")
            {
                return .file(path)
            }
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 400))
            let image = renderer.image { context in
                let colors = [UIColor.systemTeal.cgColor, UIColor.systemPink.cgColor]
                let gradient = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                    locations: [0, 1])!
                context.cgContext.drawLinearGradient(
                    gradient, start: .zero, end: CGPoint(x: 600, y: 400), options: [])
            }
            guard let data = image.pngData(), let path = ImageGenFiles.stage(data, named: "staged.png")
            else { return nil }
            return .file(path)
        }

        /// Files machines as though this device had used them, so the setup screen's list — which
        /// is the whole of what remembering a renderer buys — and every face a check can land on
        /// can be photographed without setting a real machine up first. The value is a
        /// comma-separated list of addresses; `known` is the two-machine tailnet the shots use.
        func seedRenderers(_ spec: String) {
            let addresses =
                spec == "known"
                ? ["studio", "arch"] : spec.split(separator: ",").map(String.init)
            for address in addresses {
                guard case .endpoint(let endpoint) = ForgeEndpoint.read(address) else { continue }
                ForgeStore.remember(ForgeRenderer(endpoint: endpoint, name: endpoint.host))
            }
        }

        /// The finished state is the only one with a file to look at, and a staged board has no
        /// renderer to fetch one from — so this device writes the clip itself, and the job is only
        /// handed the asset once the file it names actually exists.
        private func deliver(_ recipe: ForgeRecipe, _ asset: ForgeAsset) {
            Task { [weak self] in
                var url = ForgeSampleClip.given
                if url == nil { url = await ForgeSampleClip.make() }
                guard let self else { return }
                self.stagedClip = url
                self.board.saw(
                    Self.stagedJob(recipe) {
                        $0.submitting(at: Date().addingTimeInterval(-23))
                        $0.accepted(promptID: "p")
                        $0.delivered(asset)
                    })
                if let landed = ForgeEntry(job: self.board.job, endpoint: self.board.endpoint) {
                    self.board.filled(history: [landed] + self.board.history)
                }
                self.announce()
            }
        }

        private static func stagedJob(
            _ recipe: ForgeRecipe, _ walk: (inout ForgeJob) -> Void
        ) -> ForgeJob {
            var job = ForgeJob(recipe: recipe)
            walk(&job)
            return job
        }

        private static let plainStagedWords = [
            "a cat asleep on a warm tiled roof, late afternoon light",
            "rain on a neon street, shallow depth of field",
            "a paper boat going over a weir in slow motion",
            "a lighthouse beam sweeping fog",
            "a hand turning the page of an old atlas",
            "steam rising off a cup on a cold morning",
        ]

        private static func stagedHistory(_ recipe: ForgeRecipe) -> [ForgeEntry] {
            let words: [String] =
                ForgeStagedArt.isOn ? ForgeStagedArt.shelf.map { $0.words } : Self.plainStagedWords
            return words.enumerated().map { index, prompt in
                ForgeEntry(
                    id: "staged-\(index)", recipe: recipe.with(prompt: prompt).with(seed: 1000 + index),
                    asset: index == 2
                        ? nil : ForgeAsset(filename: "clip\(index).mp4", subfolder: "video"),
                    failure: index == 2 ? "The renderer ran out of memory" : nil,
                    finishedAt: Date().addingTimeInterval(-Double(index) * 3600))
            }
        }
    }
#endif
