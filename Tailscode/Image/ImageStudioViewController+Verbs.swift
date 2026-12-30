import CodingAgentKit
import TailscodeCore
import UIKit

/// What a picture and a render can be asked to do, and where it is offered: the bar under the stage
/// has the few that are each worth a button, and holding a tile or the stage has all of them. The
/// sets are Core's. Every row carries the picture it was offered for, so one chosen from a tile's
/// menu never lands on whatever the stage has moved on to since.
extension ImageStudioViewController {
    /// The picture the stage's verbs are about: the one on it, also while a failure stands over it.
    var stood: ImageGenExhibit? {
        switch desk.stage {
        case .showing(let exhibit): return exhibit
        case .failed(_, let over): return over
        case .empty, .making: return nil
        }
    }

    func updateVerbs() {
        if desk.refusal == nil, case .making(let job, _) = desk.stage {
            verbs.apply(verbs: renderVerbs(job), more: [])
            sideBar.apply(verbs: renderVerbs(job))
        } else if let exhibit = stood {
            let offered = pictureVerbs(exhibit)
            verbs.apply(verbs: offered, more: moreRows(for: exhibit))
            sideBar.apply(verbs: offered)
        } else {
            verbs.apply(verbs: [], more: [])
            sideBar.apply(verbs: [])
        }
        refreshSideBar()
    }

    private func pictureVerbs(_ exhibit: ImageGenExhibit) -> [StudioVerb] {
        let held = desk.isHeld(exhibit)
        let lead = leadingVerb(on: exhibit)
        let offered = ImageGenAction.buttons(hasWords: studio.hasWords(exhibit), sharing: true, tapOpens: true)
            .filter { lead == nil || Self.besideLead.contains($0) }
            .map { action in
                let isHeld = action == .reference && held
                return StudioVerb(
                    title: action.phoneTitle, hint: action.hint,
                    symbol: isHeld ? "checkmark.circle.fill" : action.symbol,
                    value: isHeld ? String(localized: "Already the reference") : nil
                ) { [weak self] in self?.perform(action, on: exhibit) }
            }
        return (lead.map { [$0] } ?? []) + offered
    }

    /// The verbs a picture keeps beside the one that leads; the others wait in the menu, so that every name in the
    /// bar has room to be read.
    private static let besideLead: [ImageGenAction] = [.reference, .save]

    /// The one thing to try next, where there is one: a first picture's change, the other half of a pair, or the free
    /// picture in Max.
    private func leadingVerb(on exhibit: ImageGenExhibit) -> StudioVerb? {
        if let change = studio.firstChange(of: exhibit) {
            return StudioVerb(title: change.title, hint: change.prompt, symbol: change.symbol, leads: true) { [weak self] in
                Theme.Haptics.tap()
                self?.studio.make(change, of: exhibit)
            }
        }
        if let other = studio.pair(of: exhibit) {
            return StudioVerb(
                title: CloudWords.compare, hint: CloudWords.compareHint(other, machine: studio.endpoint.shortName),
                symbol: CloudWords.compareSymbol, leads: true
            ) { [weak self] in
                Theme.Haptics.selection()
                self?.studio.show(other)
            }
        }
        guard studio.offersFreeMax(of: exhibit) else { return nil }
        return StudioVerb(
            title: CloudWords.tryMax, hint: CloudWords.tryMaxHint, symbol: CloudWords.maxSymbol, leads: true
        ) { [weak self] in self?.studio.paintInMax(exhibit) }
    }

    /// The same words in Max, for a menu, which has it for as long as there is something better to ask for.
    private func maxRow(_ exhibit: ImageGenExhibit) -> [UIMenuElement] {
        guard let title = studio.maxTitle(of: exhibit) else { return [] }
        return [
            UIAction(title: title, image: UIImage(systemName: CloudWords.maxSymbol)) { [weak self] _ in
                self?.studio.paintInMax(exhibit)
            }
        ]
    }

    /// What the other painter can do with it: finish this very picture in the cloud, or paint its words afresh.
    ///
    /// - Parameter leaving: takes the person back to the studio first, from a viewer that stands over it.
    func otherPainterRows(
        _ exhibit: ImageGenExhibit, leaving: @escaping (@escaping () -> Void) -> Void = { $0() }
    ) -> [UIMenuElement] {
        var rows: [UIMenuElement] = []
        let sizes = studio.finishes(of: exhibit)
        if !sizes.isEmpty {
            let menu = UIMenu(
                title: CloudWords.finish, image: UIImage(systemName: CloudWords.finishSymbol),
                children: sizes.map { size in
                    UIAction(title: size.size.name, subtitle: studio.finishLine(size)) { [weak self] _ in
                        leaving { self?.studio.finish(exhibit, at: size.size) }
                    }
                })
            menu.subtitle = CloudWords.leaves
            rows.append(menu)
        }
        if let title = studio.otherPainterTitle(for: exhibit) {
            let symbol = exhibit.cloud == nil ? CloudWords.symbol : "desktopcomputer"
            rows.append(
                UIAction(title: title, image: UIImage(systemName: symbol)) { [weak self] _ in
                    leaving { self?.studio.paintOnTheOther(exhibit) }
                })
        }
        return rows
    }

    /// The other painter for one that waits its turn or did not come.
    private func moveRow(_ job: ImageGenJob) -> [UIMenuElement] {
        guard let move = studio.moveTitle(for: job) else { return [] }
        let symbol = job.endpoint.isCloud ? "desktopcomputer" : CloudWords.symbol
        return [
            UIAction(title: move.title, subtitle: move.detail, image: UIImage(systemName: symbol)) { [weak self] _ in
                self?.studio.moveToOther(job)
            }
        ]
    }

    /// What a render can be asked while it is out.
    private func renderVerbs(_ job: ImageGenJob) -> [StudioVerb] {
        var offered: [StudioVerb] = []
        if job.canStop {
            offered.append(
                StudioVerb(title: ImageGenWords.stopTitle, hint: nil, symbol: "stop.circle") { [weak self] in
                    Theme.Haptics.tap()
                    self?.studio.stop(job)
                })
        }
        let out = desk.out.filter(\.canStop).count
        if out > 1 {
            offered.append(
                StudioVerb(
                    title: ImageGenJobWords.stopAll, hint: ImageGenJobWords.out(out),
                    symbol: "stop.fill"
                ) { [weak self] in
                    Theme.Haptics.tap()
                    self?.studio.stopAll()
                })
        }
        offered.append(
            StudioVerb(
                title: ImageGenAction.recall.title, hint: ImageGenAction.recall.hint,
                symbol: ImageGenAction.recall.symbol
            ) { [weak self] in self?.recall(job.ask) })
        return offered
    }

    /// Everything the bar has no button for, in runs a hand can tell apart.
    private func moreRows(for exhibit: ImageGenExhibit) -> [UIMenuElement] {
        let words = studio.hasWords(exhibit)
        let isLed = leadingVerb(on: exhibit) != nil
        return [
            UIMenu(options: .displayInline, children: isLed ? rows([.share, .again], on: exhibit) : []),
            UIMenu(options: .displayInline, children: words ? maxRow(exhibit) + rows([.several, .recall], on: exhibit) : []),
            UIMenu(options: .displayInline, children: otherPainterRows(exhibit)),
            UIMenu(options: .displayInline, children: goingOn(from: exhibit)),
            UIMenu(options: .displayInline, children: rows([.open], on: exhibit) + copyRows(exhibit)),
            UIMenu(options: .displayInline, children: leavingRows(exhibit) + shelfRows()),
        ]
    }

    /// The ways off the shelf.
    private func leavingRows(_ exhibit: ImageGenExhibit) -> [UIMenuElement] {
        exhibit.cloud == nil ? rows([desk.isHidden(exhibit) ? .unhide : .hide], on: exhibit) : cloudRows(for: exhibit)
    }

    func rows(_ actions: [ImageGenAction], on exhibit: ImageGenExhibit) -> [UIMenuElement] {
        actions.map { action in
            UIAction(
                title: studio.title(of: action, on: exhibit) ?? action.phoneTitle, image: UIImage(systemName: action.symbol),
                attributes: action.isDestructive ? .destructive : []
            ) { [weak self] _ in self?.perform(action, on: exhibit) }
        }
    }

    /// What starts from a picture and ends somewhere else than another picture of the same words: a
    /// clip that opens on it, or the same picture with something drawn on it.
    private func goingOn(from exhibit: ImageGenExhibit) -> [UIMenuElement] {
        [
            UIAction(
                title: ForgeWords.animateTitle, subtitle: ForgeWords.animateHint,
                image: UIImage(systemName: "film")
            ) { [weak self] _ in self?.animate(exhibit) },
            UIAction(
                title: StudioMarkupWords.title, subtitle: StudioMarkupWords.hint,
                image: UIImage(systemName: StudioMarkupWords.symbol)
            ) { [weak self] _ in self?.markUp(exhibit) },
        ]
    }

    func copyRows(_ exhibit: ImageGenExhibit) -> [UIMenuElement] {
        var rows: [UIMenuElement] = []
        let prompt = studio.caption(of: exhibit).words
        if studio.hasWords(exhibit), !prompt.isEmpty {
            rows.append(
                UIAction(
                    title: Localized.text("Copy Prompt"), image: UIImage(systemName: "text.quote")
                ) { [weak self] _ in self?.copy(words: prompt) })
        }
        if let seed = desk.seed(of: exhibit, facts: studio.facts(of: exhibit)) {
            rows.append(
                UIAction(title: Localized.text("Copy Seed"), image: UIImage(systemName: "number")) {
                    [weak self] _ in self?.copy(words: "\(seed)")
                })
        }
        return rows
    }

    private func copy(words: String) {
        UIPasteboard.general.string = words
        Theme.Haptics.success()
        notice(ImageGenWords.copiedNotice)
    }

    /// The way to what was put out of sight, and back.
    func shelfRows() -> [UIMenuElement] {
        if desk.showsHidden {
            return [
                UIAction(
                    title: ImageGenLibraryWords.showShelf,
                    image: UIImage(systemName: ImageGenAction.stage.symbol)
                ) { [weak self] _ in self?.studio.showHidden(false) }
            ]
        }
        guard desk.hiddenCount > 0 else { return [] }
        return [
            UIAction(
                title: ImageGenLibraryWords.showHidden(desk.hiddenCount),
                image: UIImage(systemName: ImageGenAction.unhide.symbol)
            ) { [weak self] _ in self?.studio.showHidden(true) }
        ]
    }
}

/// The menus a finger held on a tile or on the stage opens.
extension ImageStudioViewController: UIContextMenuInteractionDelegate {
    /// Press and hold a tile for its verbs: the caption names it, the first verb puts it on the
    /// stage, and the rest are everything the picture can do. The menu shows the whole picture, and a
    /// press on that opens it.
    func tileMenu(_ id: String) -> UIContextMenuConfiguration? {
        guard let entry = studio.entry(id) else { return nil }
        if let job = entry.job {
            return UIContextMenuConfiguration.offering() { [weak self] _ in
                self?.menu(for: job, onStage: false)
            }
        }
        guard let exhibit = entry.exhibit else { return nil }
        if let item = exhibit.item { library.describe(item) }
        let studio = self.studio
        return UIContextMenuConfiguration.offering(
            identifier: id as NSString,
            previewProvider: { StudioPeekViewController(exhibit, in: studio) }
        ) { [weak self] _ in self?.menu(for: exhibit, onStage: false) }
    }

    func menu(for exhibit: ImageGenExhibit, onStage: Bool) -> UIMenu {
        let offered = ImageGenAction.offered(
            hasWords: studio.hasWords(exhibit), hidden: desk.isHidden(exhibit), sharing: true,
            tapOpens: true)
        func run(_ wanted: [ImageGenAction]) -> [UIMenuElement] {
            rows(wanted.filter { offered.contains($0) || $0 == .stage || $0 == .open }, on: exhibit)
        }
        func section(_ children: [UIMenuElement]) -> UIMenu {
            UIMenu(options: .displayInline, children: children)
        }
        let isShown = desk.watched == nil && desk.exhibit?.id == exhibit.id
        return UIMenu(
            title: studio.caption(of: exhibit).words.ellipsized(to: 80),
            children: [
                section(run(onStage || isShown ? [.open] : [.stage, .open])),
                section(run([.save, .share, .copy])),
                section(run([.again]) + maxRow(exhibit) + run([.several, .recall])),
                section(otherPainterRows(exhibit)),
                section(run([.reference]) + goingOn(from: exhibit)),
                section(copyRows(exhibit)),
                section(leavingRows(exhibit) + (onStage ? shelfRows() : [])),
            ])
    }

    func menu(for job: ImageGenJob, onStage: Bool) -> UIMenu {
        var rows: [UIMenuElement] = []
        if job.isOut {
            if !onStage, desk.watching != job.id {
                rows.append(
                    UIAction(
                        title: ImageGenJobWords.watch,
                        image: UIImage(systemName: ImageGenAction.stage.symbol)
                    ) { [weak self] _ in self?.studio.watch(job) })
            }
            if job.canStop {
                rows.append(
                    UIAction(title: ImageGenWords.stopTitle, image: UIImage(systemName: "stop.circle")) {
                        [weak self] _ in self?.studio.stop(job)
                    })
            }
            if desk.out.filter(\.canStop).count > 1 {
                rows.append(
                    UIAction(title: ImageGenJobWords.stopAll, image: UIImage(systemName: "stop.fill")) {
                        [weak self] _ in self?.studio.stopAll()
                    })
            }
        } else {
            rows.append(
                UIAction(
                    title: ImageGenJobWords.tryAgain,
                    image: UIImage(systemName: ImageGenAction.again.symbol)
                ) { [weak self] _ in self?.studio.retry(job) })
            rows.append(
                UIAction(title: ImageGenJobWords.putAway, image: UIImage(systemName: "xmark")) {
                    [weak self] _ in self?.studio.putAway(job)
                })
        }
        rows += moveRow(job)
        rows.append(
            UIAction(
                title: ImageGenAction.recall.title, image: UIImage(systemName: ImageGenAction.recall.symbol)
            ) { [weak self] _ in self?.recall(job.ask) })
        return UIMenu(title: job.ask.prompt.ellipsized(to: 80), children: rows)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        let menu: UIMenu
        if desk.refusal == nil, case .making(let job, _) = desk.stage {
            menu = self.menu(for: job, onStage: true)
        } else if let exhibit = stood {
            menu = self.menu(for: exhibit, onStage: true)
        } else {
            return nil
        }
        return UIContextMenuConfiguration.offering() { _ in menu }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? { stagePreview() }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? { stagePreview() }

    /// The picture alone is lifted, not the ground it stands on.
    private func stagePreview() -> UITargetedPreview? {
        let picture = stage.pictureView
        guard !picture.isHidden, picture.window != nil else { return nil }
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(roundedRect: picture.bounds, cornerRadius: stage.pictureCorner)
        return UITargetedPreview(view: picture, parameters: parameters)
    }
}

/// Doing it.
extension ImageStudioViewController {
    func perform(_ action: ImageGenAction, on exhibit: ImageGenExhibit) {
        switch action {
        case .save: save(exhibit)
        case .share: share(exhibit)
        case .copy: copy(exhibit)
        case .open: open(exhibit)
        case .again: studio.again(exhibit)
        case .several: studio.again(exhibit, count: ImageGenAction.severalCount)
        case .reference:
            Theme.Haptics.selection()
            studio.start(from: exhibit)
            promptView.becomeFirstResponder()
        case .recall:
            Theme.Haptics.selection()
            studio.recall(exhibit) { [weak self] in self?.takeWords() }
        case .hide: hide(exhibit)
        case .unhide:
            Theme.Haptics.selection()
            studio.unhide(exhibit)
        case .stage:
            Theme.Haptics.selection()
            studio.show(exhibit)
        case .discard: break
        }
    }

    func recall(_ ask: ImageGenAsk) {
        Theme.Haptics.selection()
        studio.recall(ask)
        takeWords()
    }

    /// Takes a picture off the shelf, and leaves two ways to have it back: the button in the line that
    /// says so, and the system's own undo.
    func hide(_ exhibit: ImageGenExhibit) {
        Theme.Haptics.tap()
        let wasOnStage = desk.exhibit?.id == exhibit.id
        studio.hide(exhibit)
        guard let undo = undoManager else { return }
        undo.registerUndo(withTarget: studio) { studio in
            MainThread.call { studio.bringBack(exhibit, onStage: wasOnStage) }
        }
        undo.setActionName(ImageGenAction.hide.title)
    }

    /// The bytes the machine wrote and a name made of the words, rather than a re-encode of what is on
    /// screen under a number.
    private func payload(of exhibit: ImageGenExhibit) async -> ImagePayload? {
        guard let file = await studio.file(of: exhibit) else { return nil }
        if let payload = await ImagePayload.read(atPath: file.path, named: studio.fileName(of: exhibit)) {
            return payload
        }
        notice(ImageGenJobWords.fileGone(machine: studio.endpoint.shortName))
        return nil
    }

    /// Saving on a phone means the photo library, which is where a picture a person made goes.
    private func save(_ exhibit: ImageGenExhibit) {
        Task { [weak self] in
            guard let self, let payload = await self.payload(of: exhibit) else { return }
            switch await ImageExport.saveToPhotos(payload) {
            case .saved:
                Theme.Haptics.success()
                self.notice(String(localized: "Saved to Photos"))
            case .denied:
                Theme.Haptics.warning()
                self.notice(String(localized: "Allow photo access in Settings to save pictures."))
            case .failed:
                Theme.Haptics.error()
                self.notice(String(localized: "Couldn't save to Photos"))
            }
        }
    }

    private func copy(_ exhibit: ImageGenExhibit) {
        Task { [weak self] in
            guard let self, let payload = await self.payload(of: exhibit) else { return }
            ImageExport.copy(payload)
            Theme.Haptics.success()
            self.notice(ImageGenWords.copiedNotice)
        }
    }

    private func share(_ exhibit: ImageGenExhibit) {
        Task { [weak self] in
            guard let self, let payload = await self.payload(of: exhibit), self.isUp else { return }
            let item: Any = ImageExport.temporaryFile(payload) ?? payload.image
            let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = self.verbs
            sheet.popoverPresentationController?.sourceRect = self.verbs.bounds
            self.raise(sheet)
        }
    }

    /// The way to the other lane: it opens holding this picture as the clip's first frame, and its words
    /// where none are written yet. A picture the clip's machine keeps is named in its own folder so no byte
    /// travels; any other is sent.
    func animate(_ exhibit: ImageGenExhibit) {
        Theme.Haptics.tap()
        Task { [weak self] in
            guard let self, let opening = await self.opening(on: exhibit), self.isUp else { return }
            self.house?.open(opening)
        }
    }

    private func opening(on exhibit: ImageGenExhibit) async -> ForgeOpening? {
        func opened(from path: String?) -> ForgeOpening? {
            exhibit.opening(
                on: ForgeRunner.shared.endpoint, from: studio.endpoint, localPath: path,
                facts: studio.facts(of: exhibit))
        }
        if let ready = opened(from: studio.localPath(of: exhibit)) { return ready }
        guard let file = await studio.file(of: exhibit) else { return nil }
        return opened(from: file.path)
    }

    func presentSetup() {
        Theme.Haptics.tap()
        let nav = UINavigationController(rootViewController: ForgeSetupViewController())
        nav.navigationBar.prefersLargeTitles = true
        present(nav, animated: true)
    }

    /// What the machine can paint with, as the shared checklist for images and video led by pictures:
    /// the same one the video screen and the server screen open. Changing the machine goes through the
    /// renderer picker and returns to the checklist, and the studio follows the door.
    func presentMachine() {
        Theme.Haptics.tap()
        let held = studio
        MediaSetupGate.present(
            endpoint: studio.endpoint.forgeEndpoint, focus: .pictures, from: self,
            onChanged: {
                held.adoptDoor()
                held.recheckMachine()
            })
    }

    func presentLibraryPicker() {
        let picker = ImageLibraryPickerViewController(studio: studio) { [weak self] exhibit in
            self?.studio.start(from: exhibit)
            self?.promptView.becomeFirstResponder()
        }
        present(UINavigationController(rootViewController: picker), animated: true)
    }
}
