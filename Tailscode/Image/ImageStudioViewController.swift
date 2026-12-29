import MidgarCore
import TailscodeCore
import UIKit

/// Asking for a picture, and everything that happens to it afterwards.
///
/// The stage is the room and it owns the screen: the picture, or the machine's own sketch of it
/// while it is painted, at the size the render will land in, with what can be done about it directly
/// under it. Then the shelf (every picture the machine keeps, whoever made it, and every one still
/// on its way, the newest first, with the one on the stage ringed), which is a row above the brief,
/// or a column beside the stage on a screen wide enough for one. At the foot is the brief, written
/// like a sentence: what to start from, the words, how, go.
///
/// The renders are the queue's and the state is `ImageStudio`'s, neither of them this screen's:
/// backing out closes a screen, and coming back finds the same picture exactly where it was.
@MainActor
final class ImageStudioViewController: StudioScreen {
    let studio = ImageStudio.shared
    let shelf = PictureShelf(studio: ImageStudio.shared)
    let dropVeil = StudioDropVeil()
    lazy var sideBar = StudioSideBar(rooms: [
        UIBarButtonItem(
            title: ImageGenMachineWords.title, image: UIImage(systemName: "desktopcomputer"),
            primaryAction: UIAction { [weak self] _ in self?.presentMachine() }),
        UIBarButtonItem(
            title: ImageGenLibraryWords.title, image: UIImage(systemName: "photo.stack"),
            primaryAction: UIAction { [weak self] _ in self?.presentLibraryPicker() }),
    ])
    var appliedChips: String?
    /// The sentence that was typed, once the helper's paragraph has taken its place.
    var beforeEnhance: String?
    /// The same while the paragraph is still being written into the box.
    var rewriting: String?
    var intake: ImageReferenceIntake!
    /// What the card on the stage offers, in the order its buttons stand.
    var remedies: [StudioRemedy] = []
    var clock: Task<Void, Never>?
    /// Whether the empty stage was last drawn for a box with words in it.
    var framedWords = false
    /// What stands over the Studio until there is a machine to paint with.
    var firstPicture: FirstPictureView?
    let firstPictureLife = PaneLifetime()
    /// The first page as it was last heard of, before anybody read it.
    var heardFace: FirstPicture?
    /// Follows a computer that is still being set up while the cloud already paints.
    var meanwhile: PaneLifetime?
    /// They asked what it takes to paint on a computer, on a page the cloud would lead.
    var wantsComputer = false
    /// Whether a notification of this app's may be shown, which is what lets somebody walk away from a setup.
    var isToldOfReady = false
    private var progressQueued = false

    override var awaitsArrival: Bool { studio.arriving != nil }

    var desk: ImageGenDesk { studio.desk }
    var slot: ImageGenSlot { studio.slot }
    var library: ImageLibrary { studio.library }
    var frames: StudioReferenceThumbs { intake.thumbs }

    override func viewDidLoad() {
        super.viewDidLoad()
        pill.addAction(UIAction { [weak self] _ in self?.presentPainter() }, for: .touchUpInside)
        intake = ImageReferenceIntake(presenter: self, studio: studio) { [weak self] in
            self?.presentLibraryPicker()
        }
        intake.onMarkUp = { [weak self] reference in self?.markUp(reference) }
        configureStage()
        configureShelf()
        configureDock()
        configureDrop()
        VerticalBar.observe(self) { [weak self] studio in self?.refreshSideBar() }
        for name in [ImageGenStore.didChange, ForgeStore.didChange] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(doorDidChange), name: name, object: nil)
        }
        studio.watch(self) { [weak self] change in self?.studioChanged(change) }
        setPrompt(slot.promptDraft)
        rewriting = studio.draft?.original
        render(animated: false)
        followRewrite()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        room.isBare = shelf.isBare
        room.arrange()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        refreshSideBar()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshSideBar()
        studio.noticeHandler = { [weak self] line, offer in
            guard let self else { return StudioNotices.shared.tell(line, offer: offer) }
            self.notice(line, offer: offer)
        }
        hearCloud()
        guard !studio.isStaged else { return }
        lookForComputer()
        studio.adoptDoor()
        studio.checkMachine()
        studio.refreshLibrary()
        CloudDesk.shared.look()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("studio", feature: true)
        #if DEBUG
            runStagedSteps()
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        giveBackTyped()
        studio.rememberDraft(promptView.text ?? "")
        studio.flushDraft()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            firstPicture?.restyle()
            render(animated: false)
            box.restyle()
        }
        view.setNeedsLayout()
    }

    override var keys: [StudioKey] { StudioKey.allCases }

    /// The viewer, which stands over this screen without taking the focus from it, so it is asked here.
    private var viewer: ImageViewerViewController? { cover as? ImageViewerViewController }

    override func offers(_ key: StudioKey) -> Bool {
        if let viewer { return viewer.offers(key) }
        guard cover == nil else { return false }
        guard firstPicture == nil else { return key == .close || key == .videoLane }
        switch key {
        case .generate, .several: return canRender
        case .stop: return desk.stoppable != nil || rewriting != nil
        case .enhance: return !(promptView.text ?? "").trimmed().isEmpty
        case .again:
            switch desk.stage {
            case .making, .failed: return true
            case .showing(let exhibit): return studio.hasWords(exhibit)
            case .empty: return canRender
            }
        case .save, .open, .editThis, .copy: return stood != nil
        case .remove: return desk.watched.map { !$0.isOut || $0.canStop } ?? (stood != nil)
        case .previousTile, .nextTile: return !studio.entries.isEmpty
        case .close, .imageLane, .videoLane: return true
        }
    }

    override func title(of key: StudioKey) -> String {
        guard key == .remove else { return super.title(of: key) }
        guard let job = desk.watched else {
            return stood?.cloud == nil ? super.title(of: key) : CloudWords.deleteTitle
        }
        return job.isOut ? ImageGenWords.stopTitle : ImageGenJobWords.putAway
    }

    override func perform(_ key: StudioKey) {
        if let viewer { return viewer.perform(key) }
        switch key {
        case .generate: render(1)
        case .several: render(ImageGenAction.severalCount)
        case .stop: if rewriting != nil { giveBackTyped() } else { studio.stop() }
        case .enhance: enhancePressed()
        case .again: again()
        case .save: stood.map { perform(.save, on: $0) }
        case .editThis: stood.map { perform(.reference, on: $0) }
        case .open: openStage()
        case .copy: stood.map { perform(.copy, on: $0) }
        case .remove: removeFromStage()
        case .previousTile: walk(-1)
        case .nextTile: walk(1)
        case .close: escape()
        case .imageLane: house?.show(.image)
        case .videoLane: house?.show(.video)
        }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(copy(_:)): return offers(.copy)
        case #selector(paste(_:)):
            return cover == nil && (PhoneClipboard.holdsPicture(.general) || UIPasteboard.general.hasStrings)
        default: return super.canPerformAction(action, withSender: sender)
        }
    }

    override func copy(_ sender: Any?) { perform(.copy) }

    override func paste(_ sender: Any?) { pasteAnything() }
}

/// Hearing the studio, and drawing what it said.
extension ImageStudioViewController {
    @objc func doorDidChange() { render(animated: true) }

    func studioChanged(_ change: ImageStudio.Change) {
        switch change {
        case .state:
            followBrief()
            readFirstPictureAgain()
            render(animated: true)
            followRewrite()
        case .progress, .sketch:
            queueProgress()
        case .rewrite:
            followRewrite()
        case .shelf(nil):
            render(animated: true)
        case .shelf(let id?):
            shelf.refresh(id)
            guard id == desk.exhibit?.id || id == studio.newest?.id else { return }
            renderStage()
            updateVerbs()
            updateEnhance()
        }
    }

    /// The socket sends a census many times a step. The newest report wins and is drawn once the run
    /// loop has turned, so a burst of them is one frame.
    private func queueProgress() {
        guard !progressQueued else { return }
        progressQueued = true
        DispatchQueue.main.async { [weak self] in
            MainThread.call {
                guard let self else { return }
                self.progressQueued = false
                self.renderStage()
                self.shelf.refreshRenders()
            }
        }
    }

    func render(animated: Bool) {
        arrangeFirstPicture()
        renderStage()
        updateVerbs()
        shelf.apply(animated: animated)
        updateChips()
        updateRenderButton()
        box.hint = slot.hint
        updateEnhance()
        updateChrome()
        runClock()
        view.setNeedsLayout()
    }

    /// One second is the whole resolution a wait like this needs, and the clock stops the moment
    /// nothing is out: a screen that keeps a timer alive over a settled state spends frames on
    /// nothing.
    private func runClock() {
        guard studio.isPainting else {
            clock?.cancel()
            clock = nil
            return
        }
        guard clock == nil else { return }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.renderStage()
                if self.desk.out.contains(where: \.endpoint.isCloud) { self.shelf.refreshRenders() }
            }
        }
    }

    /// The machine in the bar, and the menu behind the circle beside it: start over, what was hidden,
    /// ask the shelf again, and the machine's own sheet. Starting over says beforehand what else goes
    /// with the stage (the words), and that every picture stays on the shelf.
    func updateChrome() {
        let machine = studio.reading
        pill.apply(
            machine, working: studio.isPainting, symbol: slot.paintsInCloud ? CloudWords.symbol : nil)
        var items: [UIMenuElement] = []
        if desk.canStartOver || !(promptView.text ?? "").trimmed().isEmpty {
            items.append(
                UIAction(
                    title: ImageGenWords.startOver, subtitle: ImageGenWords.startOverHint,
                    image: UIImage(systemName: "arrow.counterclockwise"), attributes: .destructive
                ) { [weak self] _ in self?.startOver() })
        }
        items += shelfRows()
        if studio.hasMachine {
            items.append(
                UIAction(
                    title: ImageGenLibraryWords.refresh, subtitle: library.line,
                    image: UIImage(systemName: "arrow.clockwise")
                ) { [weak self] _ in
                    Theme.Haptics.tap()
                    self?.studio.refreshLibrary()
                })
        }
        items.append(painterRow(machine))
        items.append(UIAction.explain(.studio, from: self))
        menuItem.menu = UIMenu(title: studio.shelfTitle, children: items)
    }

    /// Who paints, as the menu's row: the computer and how it stands, or the cloud and what is left there.
    private func painterRow(_ reading: StudioMachineReading?) -> UIAction {
        guard slot.paintsInCloud else { return machineRow(reading) { [weak self] in self?.presentMachine() } }
        return UIAction(
            title: CloudWords.balanceTitle, subtitle: reading?.fact, image: UIImage(systemName: CloudWords.symbol)
        ) { [weak self] _ in self?.presentPainter() }
    }

    /// Back to blank. The words in the box go with it, so a person who only wanted the stage gone
    /// is told beforehand what else goes — and every picture stays on the shelf.
    func startOver() {
        Theme.Haptics.tap()
        view.endEditing(true)
        beforeEnhance = nil
        studio.startOver()
        takeWords()
    }

    /// The box takes the words the brief was just given, whoever was typing in it: they asked for
    /// them.
    func takeWords() {
        beforeEnhance = nil
        setPrompt(slot.promptDraft)
        updateEnhance()
        updateChips()
    }
}
