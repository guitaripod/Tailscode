import CGtkShim
import Foundation
import TailscodeCore

/// What this desk says about the Studio while it is not what somebody is looking at.
///
/// It hears every render there is, whichever surface asked for it, and keeps quiet about one whose
/// own surface is on screen in the window in front. With that window in front and the Studio put
/// away, the window says it; otherwise the desktop does, with the picture and what can be done about
/// it on the notice. The way in to the Studio wears how it all stands as light, and the app's icon in
/// the taskbar fills while the machine works. With pictures and clips switched off in the settings it
/// is only that light. Touched only from the GLib main context.
final class StudioNotices: @unchecked Sendable {
    static let shared = StudioNotices()
    /// The light the way in to pictures wears is a different one.
    static let lightDidChange = Notification.Name("tailscode.studioNotices.lightDidChange")

    /// Something that ended with nobody looking.
    private struct Missed {
        let lane: StudioLaneKind
        let owner: String
        /// Which render it was, if it failed.
        let failure: String?
        var failed: Bool { failure != nil }
    }

    private weak var window: MainWindow?
    private var listening = false
    /// By the name of the notice about it, until somebody looks.
    private var missed: [String: Missed] = [:]
    private var clip: ForgeLight = .dark
    private var endings = ForgeEndings()
    private var mark = StudioMark.quiet
    private(set) var light: ForgeLight = .dark
    /// How many pictures are still owed, for the words beside the light.
    private(set) var out = 0

    private static let clipOwner = "forge"
    private static let revealActionID = "reveal"

    func start(in window: MainWindow) {
        self.window = window
        guard !listening else { return }
        listening = true
        ImageGenQueue.shared.watch { [weak self] event in
            if case .sketched = event { return }
            Gtk.onMain { [weak self] in self?.hear(event) }
        }
        ForgeRunner.shared.watch(self) { [weak self] in
            Gtk.onMain { [weak self] in self?.clipMoved() }
        }
        restate()
    }

    private func hear(_ event: ImageGenQueueEvent) {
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
            tailscode_launcher_update(
                DesktopIntegration.appID, next.progress ?? -1, gint64(next.count))
        }
        let pictures = missed.values.filter { $0.lane == .image }
        let shown = overview.light(
            landed: !pictures.isEmpty, failed: pictures.contains(where: \.failed))
        guard shown != light || overview.out != out else { return }
        light = shown
        out = overview.out
        NotificationCenter.default.post(name: Self.lightDidChange, object: nil)
    }

    /// Somebody has looked: whatever is on screen now is no longer news.
    func lookAgain() {
        let seen = missed.filter { isInView($0.value.lane, $0.value.owner) }.map(\.key)
        guard !seen.isEmpty else { return }
        forget(seen)
        restate()
    }

    private func forget(_ ids: [String]) {
        for id in ids { missed[id] = nil }
        Notifier.shared.lower(ids)
    }

    /// Whether the surface something belongs to is on screen in the window in front, with no viewer
    /// covering it.
    private func isInView(_ lane: StudioLaneKind, _ owner: String) -> Bool {
        guard let window, window.windowIsActive, MediaViewer.current == nil else { return false }
        if lane == .image, let pane = pane(of: owner) { return gtk_widget_get_mapped(pane.root) != 0 }
        return StudioSheet.current?.lane == lane
    }

    /// The pane in the grid that asked, while it still stands.
    private func pane(of owner: String) -> ChatPane? {
        guard owner != ImageGenQueue.mainOwner else { return nil }
        return window?.splitHost.orderedPanes.first { $0.draw?.studio.owner == owner }
    }

    /// Whether the window can be told instead of the desktop: it can be seen, and whoever is here is
    /// in this app.
    private var windowCanSay: Bool {
        guard let root = window?.window else { return false }
        return Notifier.anyWindowActive && tailscode_window_is_visible(root) != 0
    }

    var summary: String {
        let names = missed.keys.sorted().joined(separator: ",")
        return
            "light=\(light) out=\(out) mark=\(mark.progress.map { String(format: "%.2f", $0) } ?? "-")/\(mark.count) missed=\(names.isEmpty ? "-" : names)"
    }
}

/// Pictures.
extension StudioNotices {
    private func arrived(_ arrival: ImageGenArrival, data: Data?) {
        guard !isInView(.image, arrival.owner) else { return }
        missed[arrival.id] = Missed(lane: .image, owner: arrival.owner, failure: arrival.failedJob)
        guard Notifier.rules.studio else { return }
        if windowCanSay {
            guard arrival.isLast else { return }
            return say(arrival.title, arrival.body) { [weak self] in self?.open(arrival) }
        }
        Notifier.shared.raiseStudio(
            id: arrival.id, title: arrival.title, body: arrival.body,
            failed: arrival.picture == nil, picture: data, file: arrival.picture?.path,
            sounds: arrival.isLast, buttons: arrival.answers.map { ($0.rawValue, $0.title) }
        ) { [weak self] action in
            self?.answered(action, arrival)
        }
    }

    private func answered(_ action: String, _ arrival: ImageGenArrival) {
        switch ImageGenArrival.Answer(rawValue: action) {
        case .save: save(arrival)
        case .again: again(arrival)
        case .edit: edit(arrival)
        case .retry: ImageGenQueue.shared.retry(arrival: arrival.id)
        case nil: open(arrival)
        }
    }

    /// Puts the picture in front of whoever pressed, on the surface that asked for it.
    @discardableResult
    private func open(_ arrival: ImageGenArrival) -> ImageStudio {
        let studio = bring(arrival.owner)
        if let picture = arrival.picture {
            studio.show(picture.exhibit)
        } else if let job = ImageGenQueue.shared.job(behind: arrival) {
            studio.watch(job)
        }
        forget([arrival.id])
        restate()
        return studio
    }

    private func bring(_ owner: String) -> ImageStudio {
        window?.raise()
        if let window, let pane = pane(of: owner), let studio = pane.draw?.studio {
            window.splitHost.focus(pane, grabKeyboard: true)
            return studio
        }
        window?.presentImageStudio()
        return .shared
    }

    private func edit(_ arrival: ImageGenArrival) {
        let studio = open(arrival)
        if let picture = arrival.picture { studio.start(from: .made(picture)) }
    }

    private func again(_ arrival: ImageGenArrival) {
        guard let picture = arrival.picture else { return }
        forget([arrival.id])
        restate()
        (pane(of: arrival.owner)?.draw?.studio ?? .shared).again(.made(picture))
    }

    /// Writes the picture into Downloads and says where on the notice that offered to, which can then
    /// show the file where it went.
    private func save(_ arrival: ImageGenArrival) {
        guard let picture = arrival.picture else { return }
        guard let data = FileManager.default.contents(atPath: picture.path) else {
            open(arrival)
            return
        }
        forget([arrival.id])
        restate()
        let (target, wrote) = PictureDesk.put(data, named: ImageGenFacts.fileName(for: picture))
        guard wrote else { return tell(arrival, Localized.text("Could not write %@", target.path)) }
        let path = target.path
        Notifier.shared.raiseStudio(
            id: arrival.id, title: arrival.title, body: ImageGenWords.savedNotice(path: path),
            failed: false, picture: data, file: path, sounds: false,
            buttons: [(Self.revealActionID, Localized.text("Show in folder"))]
        ) { [weak self] action in
            guard action != Self.revealActionID else { return PictureDesk.reveal(path, from: nil) }
            self?.open(arrival)
        }
    }

    private func tell(_ arrival: ImageGenArrival, _ words: String) {
        Notifier.shared.raiseStudio(
            id: arrival.id, title: arrival.title, body: words, failed: true, sounds: false
        ) { [weak self] _ in
            self?.open(arrival)
        }
    }

    /// Says it in the window: in the viewer while that covers everything, else with the way there.
    private func say(
        _ title: String, _ body: String, show: @escaping @Sendable () -> Void
    ) {
        let words = "\(title.ellipsized(to: 44)) · \(body)"
        if let viewer = MediaViewer.current { return viewer.tell(words) }
        window?.toast(words, remedy: StudioRemedy(title: Localized.text("Show"), perform: show))
    }
}

/// Clips.
extension StudioNotices {
    private func arrived(_ arrival: ForgeArrival) {
        guard !isInView(.video, Self.clipOwner) else { return }
        missed[arrival.id] = Missed(
            lane: .video, owner: Self.clipOwner, failure: arrival.asset == nil ? arrival.id : nil)
        guard Notifier.rules.studio else { return }
        if windowCanSay {
            return say(arrival.title, arrival.body) { [weak self] in self?.open(arrival) }
        }
        Notifier.shared.raiseStudio(
            id: arrival.id, title: arrival.title, body: arrival.body, failed: arrival.asset == nil,
            picture: arrival.asset.flatMap { ForgePosters.read(key: ForgePosters.key(for: $0)) },
            sounds: true
        ) { [weak self] _ in
            self?.open(arrival)
        }
    }

    private func open(_ arrival: ForgeArrival) {
        window?.raise()
        window?.presentForge()
        forget([arrival.id])
        restate()
    }
}
