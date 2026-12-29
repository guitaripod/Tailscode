import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// What a picture and a render can be asked to do, and where it is offered: the capsule under the
/// stage has the few that are each worth a button, and a right click has all of them. The sets are
/// Core's. Every verb carries the picture it was offered for, so one chosen from a tile's menu never
/// lands on whatever the stage has moved on to since.
extension DrawPane {
    /// The capsule under a finished picture.
    func verbs(for exhibit: ImageGenExhibit) -> [StudioVerb] {
        let pane = Weak(self)
        var verbs = ImageGenAction.buttons(
            hasWords: studio.hasWords(exhibit), sharing: false, tapOpens: false
        ).map { verb($0, on: exhibit, isOnStage: true) }
        if let change = studio.firstChange(of: exhibit) {
            let beside = [ImageGenAction.reference, .save].map(\.rawValue)
            verbs = [changing(exhibit, to: change)] + verbs.filter { beside.contains($0.id) }
        } else {
            let after = verbs.firstIndex { $0.id == ImageGenAction.reference.rawValue }
            verbs.insert(animating(exhibit), at: after.map { $0 + 1 } ?? verbs.count)
        }
        verbs.append(
            StudioVerb(
                id: Self.moreID, glyph: "⋯", title: "", hint: ImageGenWords.moreTitle,
                perform: { pane.value?.presentMore() }))
        return verbs
    }

    /// The capsule under a render: the way to take it back, and all of them when there are several.
    func verbs(for job: ImageGenJob) -> [StudioVerb] {
        var verbs = [stopping(job, isOnStage: true)]
        if desk.out.count > 1 { verbs.append(stoppingAll()) }
        return verbs
    }

    /// Everything a picture can do, in runs a hand can tell apart: take it, make another, go on from
    /// it, and put it away.
    func sections(for exhibit: ImageGenExhibit, onStage: Bool) -> [[StudioVerb]] {
        let offered = ImageGenAction.offered(
            hasWords: studio.hasWords(exhibit), hidden: desk.isHidden(exhibit), sharing: false,
            tapOpens: false)
        func run(_ wanted: [ImageGenAction]) -> [StudioVerb] {
            wanted.filter(offered.contains).map { verb($0, on: exhibit, isOnStage: onStage) }
        }
        var taking = run([.save, .copy, .open])
        if case .made(let picture) = exhibit, FileManager.default.fileExists(atPath: picture.path) {
            let pane = Weak(self)
            taking.append(
                StudioVerb(
                    id: "reveal", glyph: "▤", title: Localized.text("Show in folder"),
                    hint: Localized.text("See the file where it is kept"),
                    perform: { pane.value?.reveal(picture.path) }))
        }
        return [
            taking, run([.again, .several, .recall]), run([.reference]) + [animating(exhibit)],
            run([.hide, .unhide]) + shelfVerbs(),
        ]
    }

    /// What a render can be asked while it is out, or once it has not come.
    func sections(for job: ImageGenJob) -> [[StudioVerb]] {
        let held = studio
        let pane = Weak(self)
        let words = StudioVerb(
            id: ImageGenAction.recall.rawValue, glyph: ImageGenAction.recall.glyph,
            title: ImageGenAction.recall.title, hint: ImageGenAction.recall.hint,
            perform: {
                held.recall(job.ask)
                pane.value?.focusPrompt()
            })
        guard job.isOut else {
            let settled = [
                StudioVerb(
                    id: "retry", glyph: ImageGenAction.again.glyph, title: ImageGenJobWords.tryAgain,
                    hint: ImageGenAction.again.hint, perform: { held.retry(job) }),
                StudioVerb(
                    id: "dismiss", glyph: "✕", title: ImageGenJobWords.putAway, hint: "",
                    perform: { held.putAway(job) }),
            ]
            return [settled, [words], shelfVerbs()]
        }
        var out: [StudioVerb] = []
        if desk.watching != job.id {
            out.append(
                StudioVerb(
                    id: "watch", glyph: ImageGenAction.stage.glyph, title: ImageGenJobWords.watch,
                    hint: "", perform: { held.watch(job) }))
        }
        out.append(stopping(job, isOnStage: desk.watching == job.id))
        if desk.out.count > 1 { out.append(stoppingAll()) }
        return [out, [words], shelfVerbs()]
    }

    /// The stage's own menu, wherever on it the pointer is: what is on it, and what can be done with
    /// the stage itself.
    func presentStageMenu(on widget: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double) {
        present(stageSections(), on: widget, x: x, y: y)
    }

    private func presentMore() {
        guard let button = shell.anchor(Self.moreID) else { return }
        present(stageSections(), on: button, x: 0, y: Double(gtk_widget_get_height(button)))
    }

    private func stageSections() -> [[StudioVerb]] {
        var sections: [[StudioVerb]]
        switch desk.stage {
        case .making(let job, _) where desk.refusal == nil: sections = self.sections(for: job)
        case .failed(let job, nil): sections = self.sections(for: job)
        default: sections = desk.exhibit.map { self.sections(for: $0, onStage: true) } ?? [shelfVerbs()]
        }
        let pane = Weak(self)
        let held = studio
        var stage = [
            StudioVerb(
                id: "paste", glyph: "⎘", title: ImageGenReferenceSource.clipboard.title,
                hint: ImageGenWords.attachHint, perform: { pane.value?.pasteReference() })
        ]
        if desk.canStartOver {
            stage.append(
                StudioVerb(
                    id: "startover", glyph: "⌫", title: ImageGenWords.startOver,
                    hint: ImageGenWords.startOverHint,
                    perform: {
                        held.startOver()
                        pane.value?.focusPrompt()
                    }))
        }
        sections.append(stage)
        return sections
    }

    /// The way to what was put out of sight, and back.
    private func shelfVerbs() -> [StudioVerb] {
        let held = studio
        if desk.showsHidden {
            return [
                StudioVerb(
                    id: "shelf", glyph: ImageGenAction.stage.glyph, title: ImageGenLibraryWords.showShelf,
                    hint: "", perform: { held.showHidden(false) })
            ]
        }
        guard desk.hiddenCount > 0 else { return [] }
        return [
            StudioVerb(
                id: "hidden", glyph: ImageGenAction.unhide.glyph,
                title: ImageGenLibraryWords.showHidden(desk.hiddenCount), hint: "",
                perform: { held.showHidden(true) })
        ]
    }

    static let moreID = "more"

    private func verb(
        _ action: ImageGenAction, on exhibit: ImageGenExhibit, isOnStage: Bool
    ) -> StudioVerb {
        let pane = Weak(self)
        return StudioVerb(
            id: action.rawValue, glyph: action.glyph, title: action.title, hint: action.hint,
            isPrimary: action == .again, key: isOnStage ? action.command?.key : nil,
            perform: { pane.value?.perform(action, on: exhibit) })
    }

    /// The one thing to try on a first picture, whole and ready to send.
    private func changing(_ exhibit: ImageGenExhibit, to change: FirstPictureChange) -> StudioVerb {
        let held = studio
        return StudioVerb(
            id: "firstchange", glyph: "✦", title: change.title, hint: change.prompt, isPrimary: true,
            perform: { held.make(change, of: exhibit) })
    }

    private func animating(_ exhibit: ImageGenExhibit) -> StudioVerb {
        let pane = Weak(self)
        return StudioVerb(
            id: "animate", glyph: "▶", title: ForgeWords.animateTitle, hint: ForgeWords.animateHint,
            perform: { pane.value?.animate(exhibit) })
    }

    private func stopping(_ job: ImageGenJob, isOnStage: Bool) -> StudioVerb {
        let held = studio
        return StudioVerb(
            id: StudioVerb.stopID, glyph: "■", title: ImageGenWords.stopTitle, hint: "",
            key: isOnStage ? ImageGenCommand.stop.key : nil, perform: { held.stop(job) })
    }

    private func stoppingAll() -> StudioVerb {
        let held = studio
        return StudioVerb(
            id: "stopall", glyph: "■", title: ImageGenJobWords.stopAll,
            hint: ImageGenJobWords.out(desk.out.count), perform: { held.stopAll() })
    }
}

/// Doing it.
extension DrawPane {
    func perform(_ action: ImageGenAction, on exhibit: ImageGenExhibit) {
        switch action {
        case .save: save(exhibit)
        case .copy: copy(exhibit)
        case .open: open(exhibit)
        case .again: studio.again(exhibit)
        case .several: studio.again(exhibit, count: ImageGenAction.severalCount)
        case .reference:
            studio.start(from: exhibit)
            focusPrompt()
        case .recall:
            studio.recall(exhibit) { [weak self] in self?.focusPrompt() }
        case .hide: studio.hide(exhibit)
        case .unhide: studio.unhide(exhibit)
        case .share, .discard, .stage: break
        }
    }

    private func save(_ exhibit: ImageGenExhibit) {
        let name = studio.fileName(of: exhibit)
        studio.withFile(of: exhibit) { [weak self] path in
            guard let self, let data = FileManager.default.contents(atPath: path) else { return }
            Gtk.saveFile(parent: self.hostWindow, suggestedName: name, data: data) { [weak self] saved in
                guard let saved else { return }
                Gtk.onMain { [weak self] in self?.say(ImageGenWords.savedNotice(path: saved)) }
            }
        }
    }

    private func copy(_ exhibit: ImageGenExhibit) {
        studio.withFile(of: exhibit) { [weak self] path in
            guard let self, let data = FileManager.default.contents(atPath: path) else { return }
            self.say(PictureDesk.copy(data))
        }
    }

    /// The file itself in the desktop's own file manager, picked out among the others.
    private func reveal(_ path: String) {
        PictureDesk.reveal(path, from: hostWindow)
    }

    /// The bridge to the other thing this app makes: the forge opened over the work, holding this
    /// picture as the clip's first frame and its words where none are written yet. A picture the
    /// clip's machine keeps is named in its own folder so no byte travels; any other is sent.
    func animate(_ exhibit: ImageGenExhibit) {
        if let opening = opening(on: exhibit, localPath: studio.localPath(of: exhibit)) {
            return openForge(opening)
        }
        studio.withFile(of: exhibit) { [weak self] path in
            guard let self, let opening = self.opening(on: exhibit, localPath: path) else { return }
            self.openForge(opening)
        }
    }

    private func opening(on exhibit: ImageGenExhibit, localPath: String?) -> ForgeOpening? {
        exhibit.opening(
            on: ForgeRunner.shared.endpoint, from: studio.endpoint, localPath: localPath,
            facts: studio.facts(of: exhibit))
    }

    private func openForge(_ opening: ForgeOpening) {
        StudioSheet.shared?.open(opening)
    }
}

/// Every picture on the shelf at full size.
extension DrawPane {
    /// Opens the viewer on a picture, with the rest of the shelf as its other pages. Opened from the
    /// stage it takes the stage along: closing it leaves there whatever was being looked at.
    func open(_ exhibit: ImageGenExhibit) {
        let shelf = entries.compactMap(\.exhibit)
        let exhibits = shelf.contains { $0.id == exhibit.id } ? shelf : [exhibit]
        let waiting = ViewerWaiting()
        let studio = self.studio
        let pane = Weak(self)
        MediaViewer.present(
            items: exhibits.map { page(for: $0, waiting: waiting) }, startKey: exhibit.id,
            landing: { handler in waiting.listen(to: studio, handler) },
            notice: { line in Gtk.onMain { pane.value?.say(line) } },
            left: isOnStage(exhibit) ? following(from: exhibit, among: exhibits) : nil)
    }

    private func isOnStage(_ exhibit: ImageGenExhibit) -> Bool {
        guard case .showing(let shown) = desk.stage else { return false }
        return shown.id == exhibit.id
    }

    private func following(
        from opened: ImageGenExhibit, among exhibits: [ImageGenExhibit]
    ) -> @Sendable (String) -> Void {
        let studio = self.studio
        return { key in
            guard key != opened.id, let last = exhibits.first(where: { $0.id == key }) else { return }
            studio.show(last)
        }
    }

    private func page(for exhibit: ImageGenExhibit, waiting: ViewerWaiting) -> MediaViewer.Item {
        let studio = self.studio
        let id = exhibit.id
        let pane = Weak(self)
        return MediaViewer.Item(
            key: id, name: studio.fileName(of: exhibit),
            facts: {
                if case .kept(let item) = exhibit, studio.library.facts[item.id] == nil {
                    waiting.add("facts " + id, for: id) { studio.library.facts[item.id] != nil }
                    studio.library.describe(item)
                }
                return studio.factsLine(of: exhibit)
            },
            tooltip: { studio.caption(of: exhibit) },
            texture: {
                let held = studio.pictures.bits(id)
                guard held == 0 else { return held }
                waiting.add("pixels " + id, for: id) { studio.pictures.bits(id) != 0 }
                return studio.smallBits(for: exhibit)
            },
            dimensions: { studio.shape(of: exhibit).map { (Int32($0.width), Int32($0.height)) } },
            original: {
                guard let path = studio.localPath(of: exhibit) else {
                    _ = studio.bits(for: exhibit)
                    return nil
                }
                return try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
            },
            fetch: { _ = studio.bits(for: exhibit) },
            release: {},
            actions: { pane.value?.pageActions(for: exhibit) ?? [] })
    }

    private func pageActions(for exhibit: ImageGenExhibit) -> [MediaViewer.Action] {
        let pane = Weak(self)
        let studio = self.studio
        var actions: [MediaViewer.Action] = []
        /// What makes or changes something is seen in the Studio, so the viewer gives way to it first.
        func leaving(_ title: String, _ then: @escaping @Sendable () -> Void) {
            actions.append(
                MediaViewer.Action(title: title) {
                    Gtk.onMain {
                        MediaViewer.current?.perform(.close)
                        then()
                    }
                })
        }
        if studio.hasWords(exhibit) {
            for action in [ImageGenAction.again, .several] {
                leaving(action.title) { pane.value?.perform(action, on: exhibit) }
            }
        }
        leaving(ImageGenAction.reference.title) { studio.start(from: exhibit) }
        leaving(ImageGenAction.stage.title) { studio.show(exhibit) }
        let words = studio.caption(of: exhibit)
        if studio.hasWords(exhibit), !words.isEmpty {
            actions.append(
                MediaViewer.Action(title: Localized.text("Copy Prompt")) {
                    Gtk.onMain { Gtk.copyToClipboard(words) }
                })
        }
        if let seed = studio.desk.seed(of: exhibit, facts: studio.facts(of: exhibit)) {
            actions.append(
                MediaViewer.Action(title: Localized.text("Copy Seed")) {
                    Gtk.onMain { Gtk.copyToClipboard("\(seed)") }
                })
        }
        if case .made(let picture) = exhibit {
            actions.append(
                MediaViewer.Action(title: Localized.text("Show in folder")) {
                    Gtk.onMain { pane.value?.reveal(picture.path) }
                })
        }
        return actions
    }
}

/// What the viewer has drawn without having all of it, so that it is drawn again once when the rest
/// arrives and not for every other thing that happens in the studio meanwhile.
private final class ViewerWaiting: @unchecked Sendable {
    private var held: [String: (key: String, hasArrived: @Sendable () -> Bool)] = [:]
    private var token: NSObjectProtocol?

    func add(_ name: String, for key: String, until hasArrived: @escaping @Sendable () -> Bool) {
        held[name] = (key, hasArrived)
    }

    func listen(
        to studio: ImageStudio, _ handler: @escaping @Sendable (String) -> Void
    ) -> @Sendable () -> Void {
        token = NotificationCenter.default.addObserver(
            forName: ImageStudio.didChange, object: nil, queue: nil
        ) { [weak self, weak studio] note in
            guard let studio, let sender = note.object as AnyObject?, sender === studio else { return }
            Gtk.onMain { [weak self] in
                guard let self else { return }
                let arrived = self.held.filter { $0.value.hasArrived() }
                for name in arrived.keys { self.held[name] = nil }
                for key in Set(arrived.values.map(\.key)) { handler(key) }
            }
        }
        return { [weak self] in self?.stop() }
    }

    private func stop() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        held = [:]
    }
}
