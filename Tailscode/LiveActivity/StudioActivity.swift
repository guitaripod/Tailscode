import ActivityKit
import MidgarCore
import TailscodeCore
import UIKit

/// Keeps the Studio's Live Activity: asked for with the first thing sent, because iOS only lets a card be
/// put up by an app that is in front. When the last of it lands the card settles where it is and says so,
/// with a sound and in place of a notice, until somebody has looked at it in the app or swiped it away. It
/// outlives the process that wrote it, so a new one reads what is standing before it says anything.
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
        /// Whether whoever holds the device is to be told how it ended, once for each ending.
        let rings: Bool
        let hold: (any UsageLockHold)?
    }

    /// What there is to see beside the words: how far the machine has got with it, or the file it starts
    /// from.
    private enum Subject: Equatable {
        case sketch(of: String)
        case start(String)
        /// The machine's sketch of a clip that starts from nothing.
        case clipSketch(of: String)
        /// What a clip starts from, where the machine keeps that: a picture of its own, or the end of
        /// another clip.
        case opening(ForgeFrame, on: ForgeEndpoint)
        /// What a notice is about: the picture that landed, by the file it is in.
        case landed(String, file: String?)
        /// The first frame of a clip that landed, read off its machine.
        case poster(ForgeArrival)
        /// What the process before this one had put on the card.
        case kept(String)

        /// Whether it is read off a machine, which can take longer than the words should wait.
        var travels: Bool {
            switch self {
            case .opening, .poster: return true
            case .sketch, .start, .clipSketch, .landed, .kept: return false
            }
        }
    }

    /// Something that ended and that nobody has looked at.
    private struct Waiting {
        let id: String
        let card: StudioCard
        let subject: Subject?
        /// Whether the card is to say it aloud, and whether it has been given that to say.
        var rings = false
        var hasRung = false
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
    /// What waits for that reading.
    private var onceAcquainted: [() -> Void] = []
    /// Whether iOS has a card of ours up that can still be written.
    private var isUp = false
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
            let isUp = card.map(Self.isStanding) ?? false
            await MainActor.run {
                Self.shared.isUp = isUp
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
        let waited = onceAcquainted
        onceAcquainted = []
        for step in waited { step() }
        StudioAlarm.shared.follow()
    }

    /// Runs it once it is known whether a card is standing, which is at once in all but the first moments of
    /// a process.
    func acquainted(_ step: @escaping () -> Void) {
        guard !isAcquainted else { return step() }
        onceAcquainted.append(step)
    }

    /// iOS put a card up, or somebody or iOS took it away. Without one the notices speak again.
    private func stands(_ isUp: Bool) {
        guard self.isUp != isUp else { return }
        self.isUp = isUp
        StudioAlarm.shared.follow()
    }

    /// Whether the card is about this very press or clip and says all there is to say of it: that more of it
    /// is still to come, or how the last thing out ended. A notice would be a second card about the same.
    func speaks(for id: String) -> Bool {
        guard isUp, AppPreferences.liveActivitiesEnabled else { return false }
        if let current = ImageGenOverview(ImageGenQueue.shared.out).current {
            return ImageGenArrival.id(of: current) == id
        }
        let runner = ForgeRunner.shared
        if !runner.isStaged, runner.isRendering { return ForgeArrival.id(of: runner.board.job) == id }
        return waiting.last?.id == id
    }

    /// Whether the card says by itself, with nobody awake here, that this should be ready by now.
    func covers(_ forecast: StudioForecast) -> Bool {
        guard isUp, AppPreferences.liveActivitiesEnabled, forecast.news == .ready else { return false }
        guard let card = working(), card.due != nil || card.isLate == true || card.isWatched == true else { return false }
        return card.isClip == forecast.isClip
    }

    /// Has the card say aloud how this ended, as a notice would have: with a sound, opened in the Dynamic
    /// Island, and in words on a watch.
    func ring(_ id: String) {
        guard let place = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting[place].rings = true
        restate()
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

    /// A clip moved, a server began or ceased to watch the machine, or Live Activities were turned off or on.
    func look() { restate() }

    /// The person is about to see the card and not the app: it gets the latest there is to see.
    @objc private func leave() {
        switch art?.subject {
        case .sketch, .clipSketch: art = nil
        case .start, .opening, .landed, .poster, .kept, nil: break
        }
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
    private func say(
        _ state: StudioActivityAttributes.ContentState?, until staleAt: Date? = nil, rings: Bool = false
    ) {
        MidgarLog.info(
            "studio card: \(state.map(Self.gist) ?? "taken down")\(rings ? ", aloud" : "")", category: .ui)
        let next = Wish(state: state, staleAt: staleAt, rings: rings, hold: Self.awake("say"))
        if case .dropped(let unsaid) = wish.yield(next) { unsaid.hold?.release() }
    }

    /// The card about what is out, or nil when nothing is.
    private func working() -> StudioCard? {
        let runner = ForgeRunner.shared
        return StudioCard(
            pictures: ImageGenOverview(ImageGenQueue.shared.out), clip: runner.isStaged ? nil : runner.board.job,
            clipMachine: runner.renderedOn?.shortName, isWatched: TurnWaitCenter.shared.watchesRenders)
    }

    private func restate(leaving: Bool = false) {
        guard isAcquainted else { return }
        if !AppPreferences.liveActivitiesEnabled { waiting = [] }
        let runner = ForgeRunner.shared
        let out = ImageGenQueue.shared.out
        untold.formUnion(out.map(\.id))
        let pictures = ImageGenOverview(out)
        let clip = runner.isStaged ? nil : runner.board.job
        let working = AppPreferences.liveActivitiesEnabled ? working() : nil
        let settled = working == nil ? waiting.last : nil
        let card = working ?? settled?.card
        if card == nil, !untold.isEmpty, AppPreferences.liveActivitiesEnabled { return }
        lookAgain(at: working.flatMap { [StudioCard.changes(after: pictures.current), $0.due].compactMap { $0 }.min() })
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
        let subject = settled.map(\.subject) ?? Self.subject(of: pictures.current, or: clip, on: runner.renderedOn)
        if settled == nil, subject == nil || turns { art = nil }
        if isSeen, let subject, subject != art?.subject {
            draw(subject)
            guard subject.travels else { return }
        }
        let isOurs = settled != nil || art?.subject == subject
        let state = StudioActivityAttributes.ContentState(card: card, art: isOurs ? art?.name : nil)
        let rings = settled?.rings == true && !isDrawing
        guard state != shown || Date() > holdsUntil || (rings && settled?.hasRung == false) else { return }
        if rings { waiting[waiting.count - 1].hasRung = true }
        shown = state
        holdsUntil = settled == nil ? card.staleAt() : .distantFuture
        say(state, until: settled == nil ? holdsUntil : nil, rings: rings)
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
        let late = card.isLate == true ? "late" : nil
        let watched = card.isWatched == true ? "watched" : nil
        return ["written", late, due ?? reached, watched, card.since == nil ? "not begun" : nil, "\(card.more) more", photo]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// A clip that starts from a picture opens on it, so that picture says more than the machine's sketch of
    /// the same frame.
    private static func subject(
        of picture: ImageGenJob?, or clip: ForgeJob?, on machine: ForgeEndpoint?
    ) -> Subject? {
        if let picture {
            guard ImageStudio.shared.sketch(of: picture) == nil else { return .sketch(of: picture.id) }
            return picture.ask.references.last.map { .start($0.path) }
        }
        guard let clip, clip.isBusy else { return nil }
        switch clip.recipe.frame {
        case .file(let path)?: return .start(ImageGenFiles.current(path))
        case .kept?, .clipEnd?:
            guard let frame = clip.recipe.frame, let machine else { return nil }
            return .opening(frame, on: machine)
        case nil: return clip.sketch == nil ? nil : .clipSketch(of: ForgeArrival.id(of: clip))
        }
    }

    /// Makes the small copy that goes on the card, which is written once it is there rather than twice.
    private func draw(_ subject: Subject) {
        guard !isDrawing else { return }
        isDrawing = true
        drawnAt = Date()
        var sketch: CGImage?
        var path: String?
        var far: (@MainActor () async -> CGImage?)?
        var kept: String?
        switch subject {
        case .sketch(let id):
            sketch = ImageGenQueue.shared.job(id).flatMap { ImageStudio.shared.sketch(of: $0) }
        case .start(let file): path = file
        case .landed(_, let file): path = file
        case .clipSketch:
            sketch = ForgeRunner.shared.board.job.sketch.flatMap(StudioSketch.decode)?.cgImage
        case .opening(let frame, let machine): far = { await StudioNotices.opening(frame, on: machine) }
        case .poster(let arrival): far = { await StudioNotices.poster(of: arrival) }
        case .kept(let name): kept = name
        }
        let hold = Self.awake("draw")
        Task { [weak self, sketch, path, far, kept] in
            defer { hold?.release() }
            var picture = sketch
            if let far { picture = await StudioNoticeDesk.soon(far) }
            let drawn = picture
            let name = if let kept { kept } else {
                await Task.detached(priority: .utility) { Self.file(drawn, orFileAt: path) }.value
            }
            guard let self else { return }
            self.isDrawing = false
            var stands: String?
            if case .poster = subject { stands = self.shown?.art }
            self.art = Art(subject: subject, name: name ?? stands)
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
            for await state in card.activityStateUpdates where state == .dismissed || state == .ended {
                guard !Task.isCancelled else { return }
                await MainActor.run { shared.stands(false) }
                guard state == .dismissed else { continue }
                if card.content.state.card.ending != nil { await MainActor.run { shared.dismissed() } }
                return
            }
        }
    }

    /// What a watch reads of an ending, and the sound of it. The card itself is what the phone shows.
    nonisolated private static func alert(_ card: StudioCard) -> AlertConfiguration {
        AlertConfiguration(
            title: LocalizedStringResource(stringLiteral: card.words),
            body: LocalizedStringResource(stringLiteral: card.doing), sound: .default)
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
        var rung: String?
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
                await MainActor.run { shared.stands(false) }
                StudioActivityArt.clear(madeBefore: wish.moment)
                continue
            }
            let content = ActivityContent(state: state, staleDate: wish.staleAt)
            if let standing = card, isStanding(standing) {
                let ending = state.card.ending?.id
                let rings = wish.rings && ending != rung
                if ending == nil || rings { rung = ending }
                await standing.update(content, alertConfiguration: rings ? alert(state.card) : nil)
                continue
            }
            guard card == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { continue }
            do {
                let made = try Activity.request(attributes: StudioActivityAttributes(), content: content)
                card = made
                ear = listen(to: made)
                await MainActor.run { shared.stands(true) }
            } catch {
                MidgarLog.info("studio card: not shown, \(error.localizedDescription)", category: .ui)
            }
        }
    }
}
