import ActivityKit
import MidgarCore
import TailscodeCore
import UIKit

/// Keeps the Studio's Live Activity: asked for with the first thing sent, because iOS only lets a card be
/// put up by an app that is in front. When the last of it lands the card settles where it is and says so,
/// beside the notice, until somebody has looked at it in the app or swiped it away. It outlives the process
/// that wrote it, so a new one reads what is standing before it says anything.
///
/// In between it is written only while somebody can see it. iOS shows neither the island nor the Lock
/// Screen over the app a card belongs to, and every write has the system draw all of its presentations
/// again, so what changes with the app in front is written once, as the app leaves the screen.
///
/// ActivityKit is only ever spoken to from one task off the main thread. Its calls wait on a daemon that is
/// not always up, and a card is the latest thing to say and never a list of them.
@MainActor
final class StudioActivity {
    static let shared = StudioActivity()

    /// The latest there is to say, with the app kept awake until it has been said.
    private struct Wish: Sendable {
        let moment = Date()
        /// Nil for no card at all.
        let state: StudioActivityAttributes.ContentState?
        let staleAt: Date?
        let hold: (any UsageLockHold)?
    }

    /// What there is to see beside the words: how far the machine has got with it, or the file it starts
    /// from.
    private enum Subject: Equatable {
        case sketch(of: String)
        case start(String)
        /// What a notice is about: the picture that landed, by the file it is in.
        case landed(String, file: String?)
        /// The first frame of a clip that landed, read off its machine.
        case poster(ForgeArrival)
        /// What the process before this one had put on the card.
        case kept(String)
    }

    /// Something that ended and that nobody has looked at.
    private struct Waiting {
        let id: String
        let card: StudioCard
        let subject: Subject?
    }

    /// A small picture kept for the card. One that could not be made has no name, and is not tried again.
    private struct Art {
        let subject: Subject
        let name: String?
    }

    private let wishes: AsyncStream<Wish>
    private let wish: AsyncStream<Wish>.Continuation
    private var shown: StudioActivityAttributes.ContentState?
    /// Until when what is shown holds.
    private var holdsUntil = Date.distantPast
    private var art: Art?
    private var drawnAt = Date.distantPast
    private var isDrawing = false
    private var isWaiting = false
    private var secondLook: Timer?
    private var started = false
    /// What ended with nobody looking, the newest last. The card is about that one once nothing is out.
    private var waiting: [Waiting] = []
    /// The pictures that were out and whose end has not been told of here. The queue lets go of one a moment
    /// before it says what became of it, and a card is not taken down on the strength of that moment.
    private var untold: Set<String> = []
    /// Whether what is standing from before this process has been read. Nothing is said until it has.
    private var isAcquainted = false
    /// Whether what a process before this one may have left standing has been taken down.
    private var isTidy = false

    /// How often a newer sketch alone is worth drawing the card again.
    private static let sketchGap: TimeInterval = 10
    /// Everything one landing sets off, the next one being begun among it, is over in less than this and is
    /// worth one drawing of the card.
    private static let breath: TimeInterval = 0.7

    private init() {
        (wishes, wish) = AsyncStream.makeStream(of: Wish.self, bufferingPolicy: .bufferingNewest(1))
    }

    func start() {
        guard !started else { return }
        started = true
        untold = Set(ImageGenQueue.shared.out.map(\.id))
        StopStudioIntent.stop = { await Self.stopEverything() }
        let wishes = wishes
        let hold = Self.awake("meet")
        Task.detached(priority: .utility) {
            let card = await Self.meet()
            let state = card?.content.state
            await MainActor.run {
                Self.shared.acquaint(with: state)
                hold?.release()
            }
            await Self.keep(wishes, standing: card)
        }
        ImageGenQueue.shared.watch { [weak self] event in
            switch event {
            case .progressed(let job) where job.expected == nil: break
            case .sketched: break
            case .progressed, .moved, .landed, .failed, .removed: return
            }
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.hear(event) }
            }
        }
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(leave), name: UIApplication.willResignActiveNotification, object: nil)
    }

    /// Takes over what the process before this one left waiting to be seen.
    private func acquaint(with standing: StudioActivityAttributes.ContentState?) {
        isAcquainted = true
        if let standing, let ending = standing.card.ending, !waiting.contains(where: { $0.id == ending.id }) {
            let subject = standing.art.map(Subject.kept)
            waiting.insert(Waiting(id: ending.id, card: standing.card, subject: subject), at: 0)
            if waiting.count == 1 {
                shown = standing
                holdsUntil = .distantFuture
                art = subject.map { Art(subject: $0, name: standing.art) }
            }
        }
        restate()
        StudioNotices.shared.lookAgain()
    }

    /// A picture ended, one way or the other, with nobody looking at the Studio.
    func settle(_ arrival: ImageGenArrival) {
        settle(StudioCard(arrival), id: arrival.id, subject: .landed(arrival.id, file: arrival.picture?.path))
    }

    func settle(_ arrival: ForgeArrival) {
        settle(StudioCard(arrival), id: arrival.id, subject: arrival.asset == nil ? nil : .poster(arrival))
    }

    private func settle(_ card: StudioCard, id: String, subject: Subject?) {
        waiting.removeAll { $0.id == id }
        waiting.append(Waiting(id: id, card: card, subject: subject))
        restate()
    }

    /// Somebody has seen how these ended, or has asked for them again.
    func seen(_ ids: [String]) { forget { ids.contains($0.id) } }

    /// Somebody has the pictures, or the clips, in front of them.
    func seen(clips: Bool) { forget { $0.card.isClip == clips } }

    private func forget(where isSeen: (Waiting) -> Bool) {
        let before = waiting.count
        waiting.removeAll(where: isSeen)
        if waiting.count != before { restate() }
    }

    /// A settled card was swiped away, which is as good as having seen it.
    private func dismissed() { forget { _ in true } }

    /// A clip moved, or Live Activities were turned off or on.
    func look() { restate() }

    /// The person is about to see the card and not the app: it gets the latest there is to see.
    @objc private func leave() {
        if case .sketch? = art?.subject { art = nil }
        restate(leaving: true)
    }

    /// Whether the card can be seen: beside the app only on a dashboard, else once the app is not in front.
    private var isInSight: Bool {
        UIApplication.shared.applicationState != .active || AppActivityController.shared.isDriving
    }

    /// What becomes of a picture is heard from `StudioNotices`, once that knows whether anybody saw it: a card
    /// that heard of the last landing first would be taken down before it could settle, and iOS puts up no
    /// new one for an app that is not in front.
    func hear(_ event: ImageGenQueueEvent) {
        switch event {
        case .landed, .failed, .removed: untold.remove(event.job.id)
        case .moved, .progressed, .sketched: break
        }
        if case .sketched(let job, _) = event {
            guard isInSight, Date().timeIntervalSince(drawnAt) >= Self.sketchGap,
                ImageGenOverview(ImageGenQueue.shared.out).current?.id == job.id
            else { return }
            return draw(.sketch(of: job.id))
        }
        guard isInSight, shown != nil, !ImageGenQueue.shared.out.isEmpty else { return restate() }
        restateSoon()
    }

    private func restateSoon() {
        guard !isWaiting else { return }
        isWaiting = true
        let hold = Self.awake("wait")
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.breath) { [weak self] in
            MainThread.call {
                self?.isWaiting = false
                self?.restate()
                hold?.release()
            }
        }
    }

    private static func awake(_ reason: String) -> (any UsageLockHold)? {
        BackgroundTaskLockGuard(application: .shared).holdAwake(reason: "StudioActivity." + reason)
    }

    /// Hands it to the one voice, and keeps the app awake until it has been said: once the last of them has
    /// landed there is nothing else to stay up for.
    private func say(_ state: StudioActivityAttributes.ContentState?, until staleAt: Date? = nil) {
        MidgarLog.info("studio card: \(state.map(Self.gist) ?? "taken down")", category: .ui)
        let next = Wish(state: state, staleAt: staleAt, hold: Self.awake("say"))
        if case .dropped(let unsaid) = wish.yield(next) { unsaid.hold?.release() }
    }

    private func restate(leaving: Bool = false) {
        guard isAcquainted else { return }
        if !AppPreferences.liveActivitiesEnabled { waiting = [] }
        let runner = ForgeRunner.shared
        let out = ImageGenQueue.shared.out
        untold.formUnion(out.map(\.id))
        let pictures = ImageGenOverview(out)
        let clip = runner.isStaged ? nil : runner.board.job
        let working = AppPreferences.liveActivitiesEnabled
            ? StudioCard(pictures: pictures, clip: clip, clipMachine: runner.renderedOn?.shortName) : nil
        let settled = working == nil ? waiting.last : nil
        let card = working ?? settled?.card
        if card == nil, !untold.isEmpty, AppPreferences.liveActivitiesEnabled { return }
        lookAgain(at: working == nil ? nil : StudioCard.changes(after: pictures.current))
        guard let card else {
            guard shown != nil || !isTidy else { return }
            isTidy = true
            shown = nil
            art = nil
            say(nil)
            return
        }
        isTidy = false
        let turns = (settled != nil) != (shown?.card.ending != nil)
        let isSeen = leaving || isInSight || settled != nil
        guard isSeen || turns || shown == nil else { return }
        let subject = settled.map(\.subject) ?? Self.subject(of: pictures.current, or: clip)
        if subject == nil || (turns && settled == nil) { art = nil }
        if isSeen, let subject, subject != art?.subject {
            draw(subject)
            guard case .poster = subject, turns else { return }
        }
        let state = StudioActivityAttributes.ContentState(card: card, art: art?.name)
        guard state != shown || Date() > holdsUntil else { return }
        shown = state
        holdsUntil = settled == nil ? card.staleAt() : .distantFuture
        say(state, until: settled == nil ? holdsUntil : nil)
    }

    /// The card has something else to say from then on, and nobody will have said anything.
    private func lookAgain(at change: Date?) {
        secondLook?.invalidate()
        secondLook = nil
        guard let change, change > Date() else { return }
        secondLook = Timer.scheduledTimer(
            withTimeInterval: change.timeIntervalSinceNow + 0.1, repeats: false
        ) { [weak self] _ in
            MainThread.call { self?.restate() }
        }
    }

    /// What a card says of itself in the log, which has none of the person's words.
    private static func gist(_ state: StudioActivityAttributes.ContentState) -> String {
        let card = state.card
        if let ending = card.ending {
            return "settled, \(ending.isFailure ? "failed" : "landed")" + (state.art == nil ? "" : ", with a picture")
        }
        let due = card.due.map { "due in \(Int($0.timeIntervalSinceNow.rounded())) s" }
        let reached = card.reached.map { "\(Int(($0 * 100).rounded()))%" }
        let photo = state.art == nil ? nil : "with a picture"
        return ["written", due ?? reached, card.since == nil ? "not begun" : nil, "\(card.more) more", photo]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private static func subject(of picture: ImageGenJob?, or clip: ForgeJob?) -> Subject? {
        if let picture {
            guard ImageStudio.shared.sketch(of: picture) == nil else { return .sketch(of: picture.id) }
            return picture.ask.references.last.map { .start($0.path) }
        }
        guard case .file(let path)? = clip?.recipe.frame else { return nil }
        return .start(path)
    }

    /// Makes the small copy that goes on the card, which is written once it is there rather than twice.
    private func draw(_ subject: Subject) {
        guard !isDrawing else { return }
        isDrawing = true
        drawnAt = Date()
        var sketch: CGImage?
        var path: String?
        var clip: ForgeArrival?
        var kept: String?
        switch subject {
        case .sketch(let id):
            sketch = ImageGenQueue.shared.job(id).flatMap { ImageStudio.shared.sketch(of: $0) }
        case .start(let file): path = file
        case .landed(_, let file): path = file
        case .poster(let arrival): clip = arrival
        case .kept(let name): kept = name
        }
        let hold = Self.awake("draw")
        Task { [weak self, sketch, path, clip, kept] in
            defer { hold?.release() }
            var picture = sketch
            if let clip { picture = await StudioNotices.poster(of: clip) }
            let drawn = picture
            let name = if let kept { kept } else {
                await Task.detached(priority: .utility) { Self.file(drawn, orFileAt: path) }.value
            }
            guard let self else { return }
            self.isDrawing = false
            self.art = Art(subject: subject, name: name ?? (clip == nil ? nil : self.shown?.art))
            self.restate()
        }
    }

    nonisolated private static func file(_ sketch: CGImage?, orFileAt path: String?) -> String? {
        let side = StudioActivityArt.side
        let drawn = sketch ?? path.flatMap {
            FileManager.default.contents(atPath: $0).flatMap { ImageLibrary.downsample($0, longestSide: CGFloat(side)) }
        }
        guard let drawn else { return nil }
        let square = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scale = max(square.width / CGFloat(drawn.width), square.height / CGFloat(drawn.height))
        let size = CGSize(width: CGFloat(drawn.width) * scale, height: CGFloat(drawn.height) * scale)
        let data = UIGraphicsImageRenderer(size: square, format: format).jpegData(withCompressionQuality: 0.7) { _ in
            UIImage(cgImage: drawn).draw(
                in: CGRect(
                    x: (square.width - size.width) / 2, y: (square.height - size.height) / 2,
                    width: size.width, height: size.height))
        }
        return StudioActivityArt.write(data)
    }

    private static func stopEverything() async {
        MidgarLog.info("studio card: stopped from the card", category: .ui)
        ImageGenQueue.shared.stopAll()
        if ForgeRunner.shared.isRendering { ForgeRunner.shared.stop() }
        shared.restate()
        try? await Task.sleep(for: .seconds(1))
    }

    /// The card a process before this one left standing. There is only ever one, so any other goes.
    nonisolated private static func meet() async -> Activity<StudioActivityAttributes>? {
        let left = Activity<StudioActivityAttributes>.activities.filter { $0.activityState != .dismissed }
        let card = left.first(where: isStanding) ?? left.first
        for stray in left where stray.id != card?.id {
            await stray.end(nil, dismissalPolicy: .immediate)
        }
        return card
    }

    nonisolated private static func isStanding(_ card: Activity<StudioActivityAttributes>) -> Bool {
        card.activityState == .active || card.activityState == .stale
    }

    /// Hears a settled card being swiped away. One this app takes down itself is no longer listened to.
    nonisolated private static func listen(
        to card: Activity<StudioActivityAttributes>
    ) -> Task<Void, Never> {
        nonisolated(unsafe) let card = card
        return Task.detached(priority: .utility) {
            for await state in card.activityStateUpdates where state == .dismissed {
                guard !Task.isCancelled else { return }
                if card.content.state.card.ending != nil { await MainActor.run { shared.dismissed() } }
                return
            }
        }
    }

    /// The one voice ActivityKit hears. A card left over from a process that is gone is taken over by the
    /// first thing there is to say, or taken down by the first silence.
    ///
    /// A card swiped away while it worked stays away until everything is over. One that had settled was about
    /// something finished, so work begun since is owed a card of its own; iOS also ends a card by itself after
    /// eight hours, and leaves it on the Lock Screen for four more.
    nonisolated private static func keep(
        _ wishes: AsyncStream<Wish>, standing left: Activity<StudioActivityAttributes>?
    ) async {
        var card = left
        var ear = left.map(listen)
        for await wish in wishes {
            defer { wish.hold?.release() }
            if let old = card, !isStanding(old), old.content.state.card.ending != nil,
                let state = wish.state, state.card.ending == nil
            {
                ear?.cancel()
                await old.end(nil, dismissalPolicy: .immediate)
                card = nil
            }
            guard let state = wish.state else {
                ear?.cancel()
                ear = nil
                await card?.end(nil, dismissalPolicy: .immediate)
                card = nil
                StudioActivityArt.clear(madeBefore: wish.moment)
                continue
            }
            let content = ActivityContent(state: state, staleDate: wish.staleAt)
            if let standing = card, isStanding(standing) {
                await standing.update(content)
                continue
            }
            guard card == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { continue }
            do {
                let made = try Activity.request(attributes: StudioActivityAttributes(), content: content)
                card = made
                ear = listen(to: made)
            } catch {
                MidgarLog.info("studio card: not shown, \(error.localizedDescription)", category: .ui)
            }
        }
    }
}
