import MidgarCore
import TailscodeCore
import UIKit

/// What this device says about the Studio while it is not what somebody is looking at.
///
/// It hears every render there is and keeps quiet about one whose own screen is up. With the app in front
/// and that screen put away, the window says it; otherwise the Live Activity does where one stands, and a
/// notice where none does, with the picture and what can be done about it. What comes while the app is being opened waits until it is clear where that led.
/// The way in to pictures wears how it all stands as light.
@MainActor
final class StudioNotices: NSObject {
    static let shared = StudioNotices()
    /// The light the way in to pictures wears is a different one.
    static let lightDidChange = Notification.Name("tailscode.studioNotices.lightDidChange")

    private enum Lane {
        case picture
        case clip
    }

    /// Something that ended.
    private enum News {
        case picture(ImageGenArrival)
        case clip(ForgeArrival)

        /// The name of the notice about it.
        var id: String {
            switch self {
            case .picture(let arrival): return arrival.id
            case .clip(let arrival): return arrival.id
            }
        }

        var lane: Lane {
            switch self {
            case .picture: return .picture
            case .clip: return .clip
            }
        }

        /// Which render it was, if it failed.
        var failure: String? {
            switch self {
            case .picture(let arrival): return arrival.failedJob
            case .clip(let arrival): return arrival.asset == nil ? arrival.id : nil
            }
        }
    }

    /// Where whoever holds this device is.
    private enum Presence {
        /// Opening the app, perhaps on their way to the very thing that just came.
        case coming
        case here
        /// Somewhere else, or looking at something of the system's that lies over the app.
        case away
    }

    /// How long a way in takes: what a notice or a link leads to opens over Home once the app is in front.
    private static let wayIn: TimeInterval = 2

    /// The newest picture nobody has looked at, kept for a card that outlives the app.
    private static let waitingKey = "tailscode.studio.waiting"

    /// What ended with nobody looking, by the name of the notice about it, until somebody looks.
    private var missed: [String: News] = [:]
    private var presence = Presence.coming
    /// What came while the app was being opened.
    private var untold: [String] = []
    private var settling: Timer?
    /// What the window says at the moment, and which notice that stands for.
    private weak var line: ToastView?
    private var lineID: String?
    private var endings = ForgeEndings()
    private(set) var light: ForgeLight = .dark
    /// How many pictures are still owed, for the words beside the light.
    private(set) var out = 0
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        ImageGenQueue.shared.watch { [weak self] event in
            if case .sketched = event { return }
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.hear(event) }
            }
        }
        let hears: [(Notification.Name, Selector)] = [
            (ForgeRunner.didChange, #selector(clipMoved)),
            (UIApplication.willEnterForegroundNotification, #selector(comesIn)),
            (UIApplication.didBecomeActiveNotification, #selector(cameForward)),
            (UIApplication.willResignActiveNotification, #selector(turnsAway)),
            (UIApplication.didEnterBackgroundNotification, #selector(left)),
        ]
        for (name, selector) in hears {
            NotificationCenter.default.addObserver(self, selector: selector, name: name, object: nil)
        }
        restate()
    }

    func hear(_ event: ImageGenQueueEvent) {
        switch event {
        case .landed(let landing):
            arrived(.picture(ImageGenArrival(landing)), data: landing.data)
        case .failed(let job):
            if let arrival = ImageGenArrival(failed: job) { arrived(.picture(arrival)) }
        case .moved, .removed:
            guard let job = event.seenTo else { break }
            let id = ImageGenArrival.id(of: job)
            if missed[id]?.failure == job.id { forget([id]) }
        case .progressed, .sketched:
            break
        }
        restate()
        StudioAlarm.shared.follow()
        StudioActivity.shared.hear(event)
    }

    @objc private func clipMoved() {
        defer {
            StudioAlarm.shared.follow()
            StudioActivity.shared.look()
        }
        let runner = ForgeRunner.shared
        guard !runner.isStaged,
            let arrival = endings.hear(
                runner.board.job, light: runner.light, on: runner.renderedOn?.shortName)
        else { return }
        arrived(.clip(arrival))
    }

    private func arrived(_ news: News, data: Data? = nil) {
        guard !isInView(news.lane) else { return }
        missed[news.id] = news
        settle(news)
        guard AppPreferences.noticeRules.studio else { return }
        switch UIApplication.shared.applicationState == .background ? .away : presence {
        case .coming: wait(with: news.id)
        case .here: say(news)
        case .away: raise(news, data: data)
        }
    }

    /// Leaves it on the card outside the app, whoever says it aloud.
    private func settle(_ news: News) {
        switch news {
        case .picture(let arrival):
            UserDefaults.standard.set(arrival.carried, forKey: Self.waitingKey)
            StudioActivity.shared.settle(arrival)
        case .clip(let arrival): StudioActivity.shared.settle(arrival)
        }
    }

    private func wait(with id: String) {
        untold.removeAll { $0 == id }
        untold.append(id)
    }

    @objc private func comesIn() { presence = .coming }

    @objc private func cameForward() {
        lookAgain()
        guard presence == .coming else { return settle() }
        settling?.invalidate()
        settling = Timer.scheduledTimer(withTimeInterval: Self.wayIn, repeats: false) { [weak self] _ in
            MainThread.call { self?.settle() }
        }
    }

    /// Whoever opened the app is where they were going, so what they did not come to see is said there.
    private func settle() {
        presence = .here
        takeUntold().forEach(say)
    }

    @objc private func turnsAway() {
        settling?.invalidate()
        presence = .away
    }

    /// They were gone again before anything could be said here.
    @objc private func left() {
        for news in takeUntold() { raise(news) }
    }

    private func takeUntold() -> [News] {
        defer { untold = [] }
        return untold.compactMap { missed[$0] }
    }

    /// What is out and what was missed, said again wherever it is shown, and only when it differs.
    private func restate() {
        let overview = ImageGenOverview(ImageGenQueue.shared.out)
        let pictures = missed.values.filter { $0.lane == .picture }
        let shown = overview.light(
            landed: !pictures.isEmpty, failed: pictures.contains { $0.failure != nil })
        guard shown != light || overview.out != out else { return }
        light = shown
        out = overview.out
        NotificationCenter.default.post(name: Self.lightDidChange, object: nil)
    }

    /// Somebody has looked: whatever is on screen now is no longer news.
    func lookAgain() {
        guard let lane = [Lane.picture, .clip].first(where: isInView) else { return }
        forget(missed.filter { $0.value.lane == lane }.map(\.key))
        StudioNoticeDesk.clear(clips: lane == .clip)
        StudioActivity.shared.seen(clips: lane == .clip)
        if lane == .picture { UserDefaults.standard.removeObject(forKey: Self.waitingKey) }
        restate()
    }

    /// Whether iOS may lay a notice over the open app, asked as it is about to. It may not when that is
    /// about something they have looked at since, for one can take its time on a busy phone, and one left
    /// for later has nothing to say to an app that can look for itself. The rest is the window's to say,
    /// unless something of the system's lies over that, or the app is open on a car's screen alone.
    func mayCover(_ id: String) -> Bool {
        guard let news = missed[id] else { return false }
        switch presence {
        case .coming: wait(with: id)
        case .here where window != nil: say(news)
        case .here, .away: return true
        }
        return false
    }

    private func forget(_ ids: [String]) {
        for id in ids {
            missed[id] = nil
            StudioAlarm.shared.giveWay(to: id)
        }
        StudioNoticeDesk.lower(ids)
        StudioActivity.shared.seen(ids)
        if let lineID, ids.contains(lineID) { line?.leave() }
    }

    private var isInFront: Bool { UIApplication.shared.applicationState == .active }

    private func isInView(_ lane: Lane) -> Bool {
        guard isInFront, let screen = StudioScreen.standing, screen.isInView else { return false }
        switch lane {
        case .picture: return screen is ImageStudioViewController
        case .clip: return screen is VideoForgeViewController
        }
    }

    /// The window somebody has in front of them, or nil while the app is not there.
    private var window: UIWindow? {
        guard isInFront else { return nil }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive }
        return scene?.keyWindow ?? scene?.windows.first { !$0.isHidden }
    }

    /// Says it in the window, over whatever is there, with a way to it. Several of one press are said with
    /// the last of them.
    private func say(_ news: News) {
        guard let window else { return raise(news) }
        let words: (title: String, body: String)
        let show: @MainActor () -> Void
        switch news {
        case .picture(let arrival):
            guard arrival.isLast else { return }
            words = (arrival.title, arrival.body)
            show = { [weak self] in self?.open(arrival) }
        case .clip(let arrival):
            words = (arrival.title, arrival.body)
            show = { [weak self] in self?.openClip(arrival.id) }
        }
        line = tell(
            "\(words.title.ellipsized(to: 44)) · \(words.body)",
            offer: StudioOffer(title: Localized.text("Show"), perform: show), in: window)
        lineID = news.id
    }

    /// Has iOS say it, in the place of what was left with it for this moment. A process that was only just
    /// started has yet to read whether a card is up.
    private func raise(_ news: News, data: Data? = nil) {
        untold.removeAll { $0 == news.id }
        StudioActivity.shared.acquainted { [weak self] in
            guard let self, self.missed[news.id] != nil else { return }
            self.sayOutside(news, data: data)
        }
    }

    /// On the card when that is about this very thing, else on a notice, and never on both.
    private func sayOutside(_ news: News, data: Data?) {
        let wasSaid = StudioAlarm.shared.giveWay(to: news.id)
        if StudioActivity.shared.speaks(for: news.id) {
            StudioNoticeDesk.lower([news.id])
            return StudioActivity.shared.ring(news.id)
        }
        switch news {
        case .picture(let arrival):
            StudioNoticeDesk.raise(arrival, picture: data, sounds: arrival.isLast && !wasSaid)
        case .clip(let arrival):
            StudioNoticeDesk.raise(arrival, sounds: !wasSaid) { await Self.poster(of: arrival) }
        }
    }

    /// Says what became of something whose own screen was closed before the answer came.
    func tell(_ words: String, offer: StudioOffer? = nil) {
        guard let window else { return }
        tell(words, offer: offer, in: window)
    }

    @discardableResult
    private func tell(_ words: String, offer: StudioOffer?, in window: UIWindow) -> ToastView {
        let line = ToastView(message: words, offer: offer, on: .material)
        line.drop(in: window)
        UIAccessibility.post(notification: .announcement, argument: words)
        return line
    }
}

/// Pictures.
extension StudioNotices {
    /// What was pressed on a notice, which may be one a closed app had raised.
    func answered(_ action: String, _ arrival: ImageGenArrival) async {
        switch ImageGenArrival.Answer(rawValue: action) {
        case .save: await save(arrival)
        case .again: again(arrival)
        case .edit:
            open(arrival)
            if let picture = arrival.picture { ImageStudio.shared.start(from: .made(picture)) }
        case .retry: retry(arrival)
        case nil: open(arrival)
        }
    }

    /// Puts the picture in front of whoever pressed. A launch that was made by the press has no window
    /// yet, so the way there waits for one.
    private func open(_ arrival: ImageGenArrival) {
        stage(arrival)
        forget([arrival.id])
        restate()
        PendingRoute.deliver(URL(string: "tailscode://images")!)
    }

    private func stage(_ arrival: ImageGenArrival) {
        let studio = ImageStudio.shared
        if let picture = arrival.picture {
            studio.show(remembered: picture)
        } else if let job = ImageGenQueue.shared.job(behind: arrival) {
            studio.watch(job)
        }
    }

    /// Puts what a settled card is about on the stage, before the way in the card's link opens. The app may
    /// have been closed since it landed.
    func stage(waiting id: String) {
        if case .picture(let arrival)? = missed[id] { return stage(arrival) }
        guard let kept = UserDefaults.standard.dictionary(forKey: Self.waitingKey),
            let arrival = ImageGenArrival(carried: kept), arrival.id == id
        else { return }
        stage(arrival)
    }

    /// Asks for another without opening anything.
    private func again(_ arrival: ImageGenArrival) {
        guard let picture = arrival.picture else { return }
        guard picture.source == .machine else { return open(arrival) }
        guard maySend(arrival) else { return }
        forget([arrival.id])
        restate()
        ImageStudio.shared.again(.made(picture))
    }

    private func retry(_ arrival: ImageGenArrival) {
        let isCloud = ImageGenQueue.shared.job(behind: arrival)?.endpoint.isCloud == true
        guard isCloud || maySend(arrival) else { return }
        ImageGenQueue.shared.retry(arrival: arrival.id)
    }

    /// A copy that may not send says so on a notice, because the price needs a window and a button
    /// pressed on the lock screen has none.
    private func maySend(_ arrival: ImageGenArrival) -> Bool {
        guard !SteerGate.mayProceed() else { return true }
        NoticeReplies.refuse(identifier: arrival.id, title: arrival.title)
        return false
    }

    /// Puts the picture in the photo library, and says on the same notice that it is there, or what is in
    /// the way. A phone that was never asked whether this app may do that can only be asked with the app in
    /// front, so the notice says so and opening it goes on with this.
    private func save(_ arrival: ImageGenArrival) async {
        guard let picture = arrival.picture,
            let payload = await ImagePayload.read(
                atPath: picture.path, named: ImageGenFacts.fileName(for: picture))
        else { return open(arrival) }
        forget([arrival.id])
        restate()
        guard isInFront || !ImageExport.isUnasked else {
            return await StudioNoticeDesk.answer(
                arrival,
                words: String(localized: "Tailscode needs permission to add pictures to your photo library."),
                picture: payload.data, owes: .save)
        }
        let words: String
        switch await ImageExport.saveToPhotos(payload) {
        case .saved: words = String(localized: "Saved to Photos")
        case .denied: words = String(localized: "Allow photo access in Settings to save pictures.")
        case .failed: words = String(localized: "Couldn't save to Photos")
        }
        guard UIApplication.shared.applicationState != .background, await comesForward() else {
            return await StudioNoticeDesk.answer(arrival, words: words, picture: payload.data)
        }
        tell(words)
    }

    /// Goes on with what a notice was opened for, once the app is in front. The press is handed over on
    /// the way there.
    func resume(_ answer: ImageGenArrival.Answer, _ arrival: ImageGenArrival) async {
        guard await comesForward() else { return }
        await answered(answer.rawValue, arrival)
    }

    /// Waits for the app to be in front, which it is not quite while it is being opened, nor while a
    /// question of the system's lies over it.
    private func comesForward() async -> Bool {
        for _ in 0..<50 where !isInFront { try? await Task.sleep(for: .milliseconds(100)) }
        return isInFront
    }
}

/// Clips.
extension StudioNotices {
    static func poster(of arrival: ForgeArrival) async -> CGImage? {
        let runner = ForgeRunner.shared
        guard let entry = runner.board.history.first(where: { $0.asset != nil && $0.asset == arrival.asset }),
            let endpoint = entry.endpoint ?? runner.endpoint,
            let url = entry.asset?.url(on: endpoint), let key = ClipPosters.key(entry, fallback: endpoint)
        else { return nil }
        return await ClipPosters.poster(of: url, key: key)?.cgImage
    }

    /// What a clip starts from, off the machine that keeps it.
    static func opening(_ frame: ForgeFrame, on machine: ForgeEndpoint) async -> CGImage? {
        switch frame {
        case .file: return nil
        case .kept(let name):
            let asset = ForgeAsset(annotated: name)
            guard let data = try? await ForgeClient(endpoint: machine).glance(asset) else { return nil }
            return await Task.detached(priority: .utility) {
                ImageLibrary.downsample(data, longestSide: CGFloat(StudioActivityArt.side * 2))
            }.value
        case .clipEnd(let asset):
            guard let url = asset.url(on: machine) else { return nil }
            let entry = ForgeRunner.shared.board.history.first { $0.asset == asset }
            let key = entry.flatMap { ClipPosters.key($0, fallback: machine) } ?? url.absoluteString
            return await ClipPosters.endFrame(of: url, key: key)?.cgImage
        }
    }

    /// The clip a notice was about, in front of whoever pressed it.
    func openClip(_ id: String) {
        forget([id])
        PendingRoute.deliver(URL(string: "tailscode://video")!)
    }
}
