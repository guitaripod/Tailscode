import AppKit
import TailscodeCore

/// What this Mac says about the Studio while it is not what somebody is looking at.
///
/// It hears every render there is, whichever surface asked for it, and keeps quiet about one whose own
/// surface is in front. With the app in front and that surface put away, the window says it; otherwise
/// macOS does, with the picture and what can be done about it on the notice. The way in to pictures
/// wears how it all stands as light, and the icon in the Dock fills while the machine works.
@MainActor
final class MacStudioNotices {
    static let shared = MacStudioNotices()
    /// The light the way in to pictures wears is a different one.
    static let lightDidChange = Notification.Name("tailscode.studioNotices.lightDidChange")

    /// Something that ended with nobody looking.
    private struct Missed {
        let lane: StudioLaneID
        let owner: String
        /// Which render it was, if it failed.
        let failure: String?
        var failed: Bool { failure != nil }
    }

    private weak var main: MainWindowController?
    private let dock = DockProgress()
    /// By the name of the notice about it, until somebody looks.
    private var missed: [String: Missed] = [:]
    /// The lanes of the Studio looked at since this app was started.
    private var looked: Set<StudioLaneID> = []
    private var clip: ForgeLight = .dark
    private var endings = ForgeEndings()
    private var mark = StudioMark.quiet
    private(set) var light: ForgeLight = .dark
    /// How many pictures are still owed, for the words beside the light.
    private(set) var out = 0

    private static let clipOwner = "forge"

    func start(main: MainWindowController) {
        guard self.main == nil else { return }
        self.main = main
        ImageGenQueue.shared.watch { [weak self] event in
            if case .sketched = event { return }
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.hear(event) }
            }
        }
        ForgeRunner.shared.watch(self) { [weak self] in self?.clipMoved() }
        for name in [
            NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(somethingCameForward), name: name, object: nil)
        }
        restate()
    }

    func hear(_ event: ImageGenQueueEvent) {
        switch event {
        case .landed(let landing):
            arrived(ImageGenArrival(landing), data: landing.data)
        case .failed(let job):
            if let arrival = ImageGenArrival(failed: job) { arrived(arrival, data: nil) }
        case .moved, .removed:
            guard let job = event.seenTo else { break }
            let id = ImageGenArrival.id(of: job)
            if missed[id]?.failure == job.id { forget([id]) }
        case .progressed, .sketched:
            break
        }
        restate()
    }

    private func clipMoved() {
        let runner = ForgeRunner.shared
        clip = runner.light
        guard !runner.isDemo else { return restate() }
        if let arrival = endings.hear(
            runner.board.job, light: clip, on: runner.renderedOn?.shortName)
        {
            arrived(arrival)
        }
        restate()
    }

    /// What is out and what was missed, said again wherever it is shown, and only when it differs.
    private func restate() {
        let overview = ImageGenOverview(ImageGenQueue.shared.out)
        let next = StudioMark(pictures: overview, clip: clip)
        if next != mark {
            mark = next
            dock.show(next)
        }
        let pictures = missed.values.filter { $0.lane == .image }
        let shown = overview.light(
            landed: !pictures.isEmpty, failed: pictures.contains(where: \.failed))
        guard shown != light || overview.out != out else { return }
        light = shown
        out = overview.out
        NotificationCenter.default.post(name: Self.lightDidChange, object: nil)
    }

    @objc private func somethingCameForward() { lookAgain() }

    /// Somebody has looked: whatever is on screen now is no longer news.
    func lookAgain() {
        for lane in StudioLaneID.allCases
        where !looked.contains(lane) && isInView(lane, ImageGenQueue.mainOwner) {
            looked.insert(lane)
            MacNotifier.shared.clearStudio(lane, except: Set(missed.keys))
        }
        let seen = missed.filter { isInView($0.value.lane, $0.value.owner) }.map(\.key)
        guard !seen.isEmpty else { return }
        forget(seen)
        restate()
    }

    /// Whether nobody has looked at what a notice is about yet, asked as it comes over the app in front.
    /// One that took its time, for its picture or on a busy machine, may be about what they have looked at
    /// since.
    func isMissed(_ id: String) -> Bool { missed[id] != nil }

    private func forget(_ ids: [String]) {
        for id in ids { missed[id] = nil }
        MacNotifier.shared.lower(ids)
    }

    /// Whether the surface something belongs to is in front of somebody. A pane under the raised sheet
    /// is not, and nothing is while the viewer covers the window.
    private func isInView(_ lane: StudioLaneID, _ owner: String) -> Bool {
        guard NSApp.isActive, !MediaViewer.shared.state.capturesKeys else { return false }
        let studio = StudioWindowController.shared
        if lane == .image, let pane = pane(of: owner)?.draw {
            return !studio.isKey && Self.shows(pane.window)
        }
        return studio.isKey && studio.current == lane && Self.shows(studio.sheet?.host)
    }

    private static func shows(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return window.isVisible && window.occlusionState.contains(.visible)
    }

    /// The pane that asked, while it still stands.
    private func pane(of owner: String) -> TranscriptViewController? {
        guard owner != ImageGenQueue.mainOwner else { return nil }
        return main?.splitPanes.orderedPanes.first { $0.draw?.owner == owner }
    }

    /// Whether the window can be told instead of the system: it can be seen, and whoever is here is in
    /// this app.
    private var windowCanSay: Bool { NSApp.isActive && Self.shows(main?.window) }

    /// Says it in the window: in the viewer while that covers everything, on the Studio itself when it
    /// is up on its other lane, over the conversation otherwise.
    private func say(_ title: String, _ body: String, show: @escaping @MainActor () -> Void) {
        let words = "\(title.ellipsized(to: 44)) · \(body)"
        let offer = StudioOffer(title: Localized.text("Show"), perform: show)
        if MediaViewer.shared.state.capturesKeys {
            MediaViewer.shared.notify(words)
        } else if StudioWindowController.shared.isKey, let sheet = StudioWindowController.shared.sheet {
            sheet.workspace.say(words, offer: offer)
        } else {
            main?.toast(words, offer: offer)
        }
    }

    /// One line for the headless driver.
    var summary: String {
        let names = missed.keys.sorted().joined(separator: ",")
        let reached = mark.progress.map { String(format: "%.2f", $0) } ?? "-"
        return "light=\(light) out=\(out) mark=\(reached)/\(mark.count) missed=\(names.isEmpty ? "-" : names)"
    }
}

/// Pictures.
extension MacStudioNotices {
    private func arrived(_ arrival: ImageGenArrival, data: Data?) {
        guard !isInView(.image, arrival.owner) else { return }
        missed[arrival.id] = Missed(lane: .image, owner: arrival.owner, failure: arrival.failedJob)
        guard MacNotifier.rules.studio else { return }
        if windowCanSay {
            guard arrival.isLast else { return }
            return say(arrival.title, arrival.body) { [weak self] in self?.open(arrival) }
        }
        MacNotifier.shared.raiseStudio(arrival, picture: data)
    }

    /// What was pressed on a notice, which may be one a closed app had raised.
    func answered(_ action: String, _ arrival: ImageGenArrival) {
        switch ImageGenArrival.Answer(rawValue: action) {
        case .save: save(arrival)
        case .again: again(arrival)
        case .edit:
            comeForward()
            edit(arrival)
        case .retry: retry(arrival)
        case nil:
            comeForward()
            open(arrival)
        }
    }

    private func comeForward() { NSApp.activate(ignoringOtherApps: true) }

    /// Puts the picture in front of whoever pressed, on the surface that asked for it.
    @discardableResult
    private func open(_ arrival: ImageGenArrival) -> ImageStudio {
        let studio = bring(arrival.owner)
        if let picture = arrival.picture {
            studio.show(.made(picture))
        } else if let job = ImageGenQueue.shared.job(behind: arrival) {
            studio.watch(job)
        }
        forget([arrival.id])
        restate()
        return studio
    }

    private func bring(_ owner: String) -> ImageStudio {
        if let pane = pane(of: owner), let slot = pane.draw {
            StudioWindowController.shared.dismiss()
            main?.showWindow(nil)
            main?.splitPanes.focus(pane, grabKeyboard: true)
            return slot.studio
        }
        main?.presentStudio(lane: .image)
        return .shared
    }

    private func edit(_ arrival: ImageGenArrival) {
        let studio = open(arrival)
        if let picture = arrival.picture { studio.start(from: .made(picture)) }
    }

    /// Asks for another without opening anything. A copy that may not send comes forward, because what
    /// it has to say about that needs a window, and one of the cloud's is counted, so its row says that first.
    private func again(_ arrival: ImageGenArrival) {
        guard let picture = arrival.picture else { return }
        guard picture.source != .cloud else {
            comeForward()
            open(arrival)
            return
        }
        if !SteerGate.mayProceed() { comeForward() }
        forget([arrival.id])
        restate()
        (pane(of: arrival.owner)?.draw?.studio ?? .shared).again(.made(picture))
    }

    private func retry(_ arrival: ImageGenArrival) {
        if ImageGenQueue.shared.job(behind: arrival)?.endpoint.isCloud != true {
            if !SteerGate.mayProceed() { comeForward() }
            guard SteerGate.steer({ [weak self] in self?.retry(arrival) }) else { return }
        }
        ImageGenQueue.shared.retry(arrival: arrival.id)
    }

    /// Writes the picture into Downloads, and says where on a notice that can show it there.
    private func save(_ arrival: ImageGenArrival) {
        forget([arrival.id])
        restate()
        guard let picture = arrival.picture,
            let data = FileManager.default.contents(atPath: picture.path)
        else {
            comeForward()
            open(arrival)
            return
        }
        let (words, file) = PictureDesk.put(data, named: ImageGenFacts.fileName(for: picture))
        MacNotifier.shared.raiseSaved(id: arrival.id, title: arrival.title, body: words, file: file)
    }
}

/// Clips.
extension MacStudioNotices {
    private func arrived(_ arrival: ForgeArrival) {
        guard !isInView(.video, Self.clipOwner) else { return }
        missed[arrival.id] = Missed(
            lane: .video, owner: Self.clipOwner, failure: arrival.asset == nil ? arrival.id : nil)
        guard MacNotifier.rules.studio else { return }
        if windowCanSay {
            return say(arrival.title, arrival.body) { [weak self] in self?.openClip(arrival.id) }
        }
        let runner = ForgeRunner.shared
        let entry = runner.board.history.first { $0.asset != nil && $0.asset == arrival.asset }
        Task { @MainActor in
            var poster: NSImage?
            if let entry { poster = await MacClipPosters.poster(for: entry, via: runner) }
            MacNotifier.shared.raiseStudio(arrival, poster: poster)
        }
    }

    /// The clip a notice was about, in front of whoever pressed it.
    func openClip(_ id: String) {
        comeForward()
        main?.presentForge()
        forget([id])
        restate()
    }
}
