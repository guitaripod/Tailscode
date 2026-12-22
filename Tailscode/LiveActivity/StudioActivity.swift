import ActivityKit
import MidgarCore
import TailscodeCore
import UIKit

/// Keeps the Studio's Live Activity: asked for with the first thing sent, because iOS only lets a card be
/// put up by an app that is in front, and taken down with the last thing that lands, when a notice says so
/// instead.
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
        StopStudioIntent.stop = { await Self.stopEverything() }
        let wishes = wishes
        Task.detached(priority: .utility) { await Self.keep(wishes) }
        ImageGenQueue.shared.watch { [weak self] event in
            if case .progressed(let job) = event, job.expected != nil { return }
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.hear(event) }
            }
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(look), name: ForgeRunner.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(leave), name: UIApplication.willResignActiveNotification, object: nil)
        restate()
    }

    /// A clip moved, or Live Activities were turned off or on.
    @objc func look() { restate() }

    /// The person is about to see the card and not the app: it gets the latest there is to see.
    @objc private func leave() {
        if case .sketch? = art?.subject { art = nil }
        restate(leaving: true)
    }

    /// Whether the card can be seen: beside the app only on a dashboard, else once the app is not in front.
    private var isInSight: Bool {
        UIApplication.shared.applicationState != .active || AppActivityController.shared.isDriving
    }

    private func hear(_ event: ImageGenQueueEvent) {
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
        let runner = ForgeRunner.shared
        let pictures = ImageGenOverview(ImageGenQueue.shared.out)
        let clip = runner.isStaged ? nil : runner.board.job
        let card = AppPreferences.liveActivitiesEnabled
            ? StudioCard(pictures: pictures, clip: clip, clipMachine: runner.renderedOn?.shortName) : nil
        lookAgain(at: card == nil ? nil : StudioCard.changes(after: pictures.current))
        guard let card else {
            guard shown != nil || !isTidy else { return }
            isTidy = true
            shown = nil
            art = nil
            say(nil)
            return
        }
        isTidy = false
        let isSeen = leaving || isInSight
        guard isSeen || shown == nil else { return }
        let subject = Self.subject(of: pictures.current, or: clip)
        if subject == nil { art = nil }
        if isSeen, let subject, subject != art?.subject { return draw(subject) }
        let state = StudioActivityAttributes.ContentState(card: card, art: art?.name)
        guard state != shown || Date() > holdsUntil else { return }
        shown = state
        holdsUntil = card.staleAt()
        say(state, until: holdsUntil)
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
        switch subject {
        case .sketch(let id):
            sketch = ImageGenQueue.shared.job(id).flatMap { ImageStudio.shared.sketch(of: $0) }
        case .start(let file): path = file
        }
        let hold = Self.awake("draw")
        Task { [weak self, sketch, path] in
            defer { hold?.release() }
            let name = await Task.detached(priority: .utility) { Self.file(sketch, orFileAt: path) }.value
            guard let self else { return }
            self.isDrawing = false
            self.art = Art(subject: subject, name: name)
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

    /// The one voice ActivityKit hears. A card left over from a process that is gone is taken over by the
    /// first thing there is to say, or taken down by the first silence.
    nonisolated private static func keep(_ wishes: AsyncStream<Wish>) async {
        var card = Activity<StudioActivityAttributes>.activities.first
        for stray in Activity<StudioActivityAttributes>.activities where stray.id != card?.id {
            await stray.end(nil, dismissalPolicy: .immediate)
        }
        for await wish in wishes {
            defer { wish.hold?.release() }
            guard let state = wish.state else {
                await card?.end(nil, dismissalPolicy: .immediate)
                card = nil
                StudioActivityArt.clear(madeBefore: wish.moment)
                continue
            }
            let content = ActivityContent(state: state, staleDate: wish.staleAt)
            if let standing = card, standing.activityState == .active || standing.activityState == .stale {
                await standing.update(content)
                continue
            }
            guard card == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { continue }
            do {
                card = try Activity.request(attributes: StudioActivityAttributes(), content: content)
            } catch {
                MidgarLog.info("studio card: not shown, \(error.localizedDescription)", category: .ui)
            }
        }
    }
}
