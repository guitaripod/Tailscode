import AppKit
import CodingAgentKit
import TailscodeCore

/// What a picture and a render can be asked to do, and where it is offered: the capsule under the
/// stage has the few that are each worth a button, and a right click has all of them. The sets are
/// Core's. Every row carries the picture it was offered for, so one chosen from a tile's menu never
/// lands on whatever the stage has moved on to since.
extension ImageLane {
    func tileMenu(for item: StudioShelfItem) -> [[StudioMenuRow]] {
        guard let entry = studio.entry(item.id) else { return shelfMenu() }
        if let job = entry.job { return sections(for: job) }
        guard let exhibit = entry.exhibit else { return shelfMenu() }
        return [putting(exhibit)] + sections(for: exhibit)
    }

    /// The way to what was put out of sight, and back.
    func shelfMenu() -> [[StudioMenuRow]] {
        let studio = self.studio
        if desk.showsHidden {
            return [[
                StudioMenuRow(
                    id: "shelf", title: ImageGenLibraryWords.showShelf, symbol: ImageGenAction.stage.symbol
                ) { studio.showHidden(false) }
            ]]
        }
        guard desk.hiddenCount > 0 else { return [] }
        return [[
            StudioMenuRow(
                id: "hidden", title: ImageGenLibraryWords.showHidden(desk.hiddenCount),
                symbol: ImageGenAction.unhide.symbol
            ) { studio.showHidden(true) }
        ]]
    }

    /// The stage's own menu, wherever on it the pointer is: what is on it, and what can be done with
    /// the stage itself.
    func stageMenu() -> [[StudioMenuRow]] {
        var sections: [[StudioMenuRow]]
        switch desk.stage {
        case .making(let job, _) where desk.refusal == nil: sections = self.sections(for: job)
        case .failed(let job, nil): sections = self.sections(for: job)
        default: sections = desk.exhibit.map { self.sections(for: $0) } ?? shelfMenu()
        }
        var stage: [StudioMenuRow] = []
        if StudioDrop.accepts(.general) {
            stage.append(
                StudioMenuRow(
                    id: "paste", title: ImageGenReferenceSource.clipboard.title,
                    symbol: ImageGenReferenceSource.clipboard.symbol, hint: ImageGenWords.attachHint
                ) { [weak self] in self?.hold(StudioDrop.readAll(.general)) })
        }
        if desk.canStartOver {
            stage.append(
                StudioMenuRow(
                    id: "startover", title: ImageGenWords.startOver, symbol: "eraser",
                    hint: ImageGenWords.startOverHint
                ) { [weak self] in self?.startOver() })
        }
        sections.append(stage)
        return sections
    }

    private func putting(_ exhibit: ImageGenExhibit) -> [StudioMenuRow] {
        guard desk.watched != nil || desk.exhibit?.id != exhibit.id else { return [] }
        let studio = self.studio
        let action = ImageGenAction.stage
        return [
            StudioMenuRow(id: action.rawValue, title: action.title, symbol: action.symbol, hint: action.hint) {
                studio.show(exhibit)
            }
        ]
    }

    /// Everything a picture can do, in runs a hand can tell apart: take it, make another, go on from
    /// it, and put it away.
    private func sections(for exhibit: ImageGenExhibit) -> [[StudioMenuRow]] {
        let offered = ImageGenAction.offered(
            hasWords: studio.hasWords(exhibit), hidden: desk.isHidden(exhibit), sharing: true,
            tapOpens: false)
        func run(_ wanted: [ImageGenAction]) -> [StudioMenuRow] {
            wanted.filter(offered.contains).map { row($0, on: exhibit) }
        }
        let leaving = exhibit.cloud == nil ? run([.hide, .unhide]) : cloudRows(for: exhibit)
        return [
            run([.save, .share, .copy, .open]) + revealing(exhibit),
            run([.again]) + maxRow(exhibit) + run([.several, .recall]),
            otherPainterRows(exhibit),
            run([.reference]) + [animating(exhibit)],
            leaving + shelfMenu().flatMap { $0 },
        ]
    }

    /// What a render can be asked while it is out, or once it has not come.
    private func sections(for job: ImageGenJob) -> [[StudioMenuRow]] {
        let studio = self.studio
        let words = StudioMenuRow(StudioStageVerb(.recall)) { [weak self] in
            studio.recall(job.ask)
            self?.takeWords()
        }
        guard job.isOut else {
            let settled = [
                StudioMenuRow(
                    id: "retry", title: ImageGenJobWords.tryAgain, symbol: ImageGenAction.again.symbol
                ) { studio.retry(job) },
                StudioMenuRow(id: "dismiss", title: ImageGenJobWords.putAway, symbol: "xmark") {
                    studio.putAway(job)
                },
            ]
            return [settled, moveRow(job), [words]] + shelfMenu()
        }
        var out: [StudioMenuRow] = []
        if desk.watching != job.id {
            out.append(
                StudioMenuRow(id: "watch", title: ImageGenJobWords.watch, symbol: ImageGenAction.stage.symbol) {
                    studio.watch(job)
                })
        }
        if job.canStop { out.append(StudioMenuRow(.stop) { studio.stop(job) }) }
        let stoppable = desk.out.filter(\.canStop).count
        if stoppable > 1 { out.append(StudioMenuRow(.stopAll(stoppable)) { studio.stopAll() }) }
        return [out, moveRow(job), [words]] + shelfMenu()
    }

    private func row(_ action: ImageGenAction, on exhibit: ImageGenExhibit) -> StudioMenuRow {
        StudioMenuRow(
            id: action.rawValue, title: studio.title(of: action, on: exhibit) ?? action.title, symbol: action.symbol,
            hint: action.hint
        ) { [weak self] in self?.perform(action, on: exhibit) }
    }

    /// The same words in Max, for as long as there is something better to ask for.
    private func maxRow(_ exhibit: ImageGenExhibit) -> [StudioMenuRow] {
        guard let title = studio.maxTitle(of: exhibit) else { return [] }
        return [
            StudioMenuRow(
                id: StudioStageVerb.maxID, title: title, symbol: CloudWords.maxSymbol, hint: CloudWords.tryMaxHint
            ) { [weak self] in self?.studio.paintInMax(exhibit) }
        ]
    }

    /// What the other painter can do with it: finish this very picture in the cloud, or paint its words afresh.
    private func otherPainterRows(_ exhibit: ImageGenExhibit) -> [StudioMenuRow] {
        var rows: [StudioMenuRow] = []
        let sizes = studio.finishes(of: exhibit)
        if !sizes.isEmpty {
            let choices = sizes.map { size in
                StudioMenuRow(id: "finish." + size.size.name, title: size.size.name, symbol: "", detail: studio.finishLine(size)) {
                    [weak self] in self?.studio.finish(exhibit, at: size.size)
                }
            }
            rows.append(
                StudioMenuRow(
                    id: "finish", title: CloudWords.finish, symbol: CloudWords.finishSymbol, hint: CloudWords.finishHint,
                    detail: CloudWords.leaves, choices: choices
                ) {})
        }
        if let title = studio.otherPainterTitle(for: exhibit) {
            rows.append(
                StudioMenuRow(
                    id: "other", title: title, symbol: exhibit.cloud == nil ? CloudWords.symbol : "desktopcomputer",
                    hint: CloudWords.sameWordsHint
                ) { [weak self] in self?.studio.paintOnTheOther(exhibit) })
        }
        return rows
    }

    /// The other painter for one that waits its turn or did not come.
    private func moveRow(_ job: ImageGenJob) -> [StudioMenuRow] {
        guard let move = studio.moveTitle(for: job) else { return [] }
        return [
            StudioMenuRow(
                id: "move", title: move.title, symbol: job.endpoint.isCloud ? "desktopcomputer" : CloudWords.symbol,
                detail: move.detail
            ) { [weak self] in self?.studio.moveToOther(job) }
        ]
    }

    private func animating(_ exhibit: ImageGenExhibit) -> StudioMenuRow {
        StudioMenuRow(.animate) { [weak self] in self?.animate(exhibit) }
    }

    /// The file itself, picked out in the Finder, for a picture this Mac holds.
    private func revealing(_ exhibit: ImageGenExhibit) -> [StudioMenuRow] {
        guard case .made(let picture) = exhibit, FileManager.default.fileExists(atPath: picture.path)
        else { return [] }
        return [
            StudioMenuRow(id: "reveal", title: Localized.text("Show in Finder"), symbol: "folder") {
                StudioFiles.reveal(URL(fileURLWithPath: picture.path))
            }
        ]
    }
}

/// Doing it.
extension ImageLane {
    /// A verb of the capsule, which is always about what the stage is showing now.
    func performOnStage(_ verb: StudioStageVerb) {
        switch verb.id {
        case StudioStageVerb.stop.id: studio.stop()
        case StudioStageVerb.stopAll(0).id: studio.stopAll()
        case StudioStageVerb.more.id: presentMore()
        case StudioStageVerb.animate.id: stood.map(animate)
        case StudioStageVerb.changeID:
            guard let exhibit = stood, let change = studio.firstChange(of: exhibit) else { return }
            studio.make(change, of: exhibit)
            takeWords()
        case StudioStageVerb.compareID: stood.flatMap(studio.pair).map(studio.show)
        case StudioStageVerb.maxID: stood.map(studio.paintInMax)
        default:
            guard let action = verb.imageAction, let exhibit = stood else { return }
            perform(action, on: exhibit)
        }
    }

    private func presentMore() {
        guard let menu = StudioMenuRow.menu(stageMenu()),
            let button = imageStage.anchor(for: StudioStageVerb.more.id)
        else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 6), in: button)
    }

    func perform(_ action: ImageGenAction, on exhibit: ImageGenExhibit) {
        switch action {
        case .save: save(exhibit)
        case .share: share(exhibit)
        case .copy: copy(exhibit)
        case .open: open(exhibit)
        case .again: studio.again(exhibit)
        case .several: studio.again(exhibit, count: ImageGenAction.severalCount)
        case .reference:
            studio.start(from: exhibit)
            MacHaptics.shared.play(.selection)
            imageDock.focusWords()
        case .recall: studio.recall(exhibit) { [weak self] in self?.takeWords() }
        case .hide: hide(exhibit)
        case .unhide: studio.unhide(exhibit)
        case .stage: studio.show(exhibit)
        case .discard: break
        }
    }

    /// The box takes the words the brief was just given, whoever was typing in it: they asked for them.
    func takeWords() { imageDock.take(brief: studio.slot.promptDraft) }

    private func startOver() {
        studio.startOver()
        takeWords()
    }

    /// Takes a picture off the shelf, and leaves the window a way to have it back: the Edit menu's
    /// Undo, beside the one in the line that says it.
    func hide(_ exhibit: ImageGenExhibit) {
        let wasOnStage = desk.exhibit?.id == exhibit.id
        studio.hide(exhibit)
        guard let undo = imageStage.window?.undoManager else { return }
        undo.registerUndo(withTarget: studio) { studio in
            MainThread.call { studio.bringBack(exhibit, onStage: wasOnStage) }
        }
        undo.setActionName(ImageGenAction.hide.title)
    }

    private func save(_ exhibit: ImageGenExhibit) {
        let name = studio.fileName(of: exhibit)
        Task { [weak self] in
            guard let self, let file = await self.studio.file(of: exhibit) else { return }
            StudioFiles.save(file: file, name: name, window: self.imageStage.window) { [weak self] line, offer in
                self?.say(line, offer: offer)
            }
        }
    }

    private func share(_ exhibit: ImageGenExhibit) {
        Task { [weak self] in
            guard let self, let file = await self.studio.file(of: exhibit) else { return }
            StudioFiles.share(file, from: MediaViewer.shared.standing ?? self.imageStage)
        }
    }

    private func copy(_ exhibit: ImageGenExhibit) {
        Task { [weak self] in
            guard let self, let file = await self.studio.file(of: exhibit),
                let data = await Task.detached(operation: { FileManager.default.contents(atPath: file.path) }).value
            else { return }
            self.say(PictureDesk.copy(data))
        }
    }

    /// The bridge to the other thing this app makes: the Video lane, holding this picture as the clip's
    /// first frame and its words where none are written yet. A picture the clip's machine keeps is
    /// named in its own folder so no byte travels; any other is sent.
    func animate(_ exhibit: ImageGenExhibit) {
        if let opening = opening(on: exhibit, localPath: studio.localPath(of: exhibit)) {
            onAnimate?(opening)
            return
        }
        Task { [weak self] in
            guard let self, let file = await self.studio.file(of: exhibit),
                let opening = self.opening(on: exhibit, localPath: file.path)
            else { return }
            self.onAnimate?(opening)
        }
    }

    private func opening(on exhibit: ImageGenExhibit, localPath: String?) -> ForgeOpening? {
        exhibit.opening(
            on: ForgeRunner.shared.endpoint, from: studio.endpoint, localPath: localPath,
            facts: studio.facts(of: exhibit))
    }
}

/// Every picture on the shelf at full size.
extension ImageLane {
    func openStage() {
        guard let exhibit = stood else { return }
        open(exhibit)
    }

    /// Opens the viewer on a picture, with the rest of the shelf as its other pages. Opened from the
    /// stage it flies out of it and takes it along: closing it leaves there whatever was being looked
    /// at.
    func open(_ exhibit: ImageGenExhibit) {
        let shelf = studio.entries.compactMap(\.exhibit)
        let exhibits = shelf.contains { $0.id == exhibit.id } ? shelf : [exhibit]
        let pages = Dictionary(exhibits.map { (Self.page($0), $0) }, uniquingKeysWith: { first, _ in first })
        let studio = self.studio
        var companion = ViewerCompanion()
        companion.more = { [weak self] key in
            guard let self, let shown = pages[key] else { return nil }
            return StudioMenuRow.menu(self.viewerMenu(for: shown))
        }
        let strip = StudioStripPictures { [weak self] in
            await self?.tileThumbnail(StudioShelfItem(id: $0, words: ""))
        }
        companion.small = { strip.held[$0.key] }
        companion.askSmall = { item in pages[item.key].map { strip.ask($0.id, as: item.key) } }
        if case .showing(let shown) = desk.stage, shown.id == exhibit.id {
            companion.stands = { [weak imageStage] key in
                pages[key].flatMap { imageStage?.stand(for: $0.id) }
            }
            companion.left = { key in
                guard let last = pages[key], last.id != exhibit.id else { return }
                studio.show(last)
            }
        }
        ImageViewer.present(
            items: exhibits.map { shown in
                ImageViewer.Item(
                    key: Self.page(shown), name: studio.fileName(of: shown),
                    reference: FileReference(path: shown.id), naming: { studio.fileName(of: shown) })
            },
            startKey: Self.page(exhibit), host: imageStage.window,
            fetch: { [weak self] _, key in pages[key].map { self?.deliver($0, as: key) } },
            companion: companion, toast: { [weak self] line in self?.onNotice?(line, nil) })
    }

    private static func page(_ exhibit: ImageGenExhibit) -> String { "studio:" + exhibit.id }

    /// Brings a page's own bytes to the viewer, and keeps the stage's size of them while they are here,
    /// so leaving on that page finds the stage already holding it.
    private func deliver(_ exhibit: ImageGenExhibit, as key: String) {
        let studio = self.studio
        Task {
            if case .kept(let item) = exhibit { studio.library.describe(item) }
            guard let file = await studio.file(of: exhibit) else { return }
            let read = await Task.detached(priority: .userInitiated) { () -> (DecodedImage, CGImage?)? in
                guard let data = FileManager.default.contents(atPath: file.path),
                    let decoded = ImageStore.decode(data)
                else { return nil }
                return (decoded, ImageStudio.stageBitmap(data))
            }.value
            guard let read else { return }
            if let bitmap = read.1 { studio.keep(bitmap, as: exhibit.id) }
            ImageStore.shared.store(read.0, forKey: key)
        }
    }

    /// What a page of the viewer offers beyond its own copy and save. Whatever makes or changes
    /// something leaves the viewer first, because the Studio is where it happens.
    private func viewerMenu(for exhibit: ImageGenExhibit) -> [[StudioMenuRow]] {
        func leaving(_ row: StudioMenuRow) -> StudioMenuRow {
            StudioMenuRow(
                id: row.id, title: row.title, symbol: row.symbol, hint: row.hint, detail: row.detail,
                choices: row.choices.map(leaving)
            ) {
                MediaViewer.shared.close()
                row.perform()
            }
        }
        let words = studio.hasWords(exhibit)
        let making =
            words
            ? ([row(.again, on: exhibit)] + maxRow(exhibit) + [row(.several, on: exhibit), row(.recall, on: exhibit)])
                .map(leaving) : []
        let going = [leaving(row(.reference, on: exhibit)), leaving(animating(exhibit))]
        var copying: [StudioMenuRow] = []
        let prompt = studio.caption(of: exhibit).words
        if words, !prompt.isEmpty {
            copying.append(
                StudioMenuRow(id: "prompt", title: Localized.text("Copy Prompt"), symbol: "text.quote") {
                    RowKit.copyToClipboard(prompt)
                })
        }
        if let seed = desk.seed(of: exhibit, facts: studio.facts(of: exhibit)) {
            copying.append(
                StudioMenuRow(id: "seed", title: Localized.text("Copy Seed"), symbol: "number") {
                    RowKit.copyToClipboard("\(seed)")
                })
        }
        return [
            making, otherPainterRows(exhibit).map(leaving), going + [leaving(row(.stage, on: exhibit))], copying,
            revealing(exhibit) + [row(.share, on: exhibit)], cloudRows(for: exhibit).map(leaving),
        ]
    }
}

/// The shelf's small copies as the viewer's filmstrip draws them, asked for once each while the viewer
/// they were made for is up.
@MainActor
private final class StudioStripPictures {
    private(set) var held: [String: NSImage] = [:]
    private var asked: Set<String> = []
    private let load: (String) async -> NSImage?

    init(load: @escaping (String) async -> NSImage?) { self.load = load }

    func ask(_ id: String, as key: String) {
        guard asked.insert(key).inserted else { return }
        Task {
            guard let picture = await load(id) else { return }
            held[key] = picture
            NotificationCenter.default.post(
                name: PictureSmall.landed, object: nil, userInfo: [PictureSmall.keyInfo: key])
        }
    }
}
