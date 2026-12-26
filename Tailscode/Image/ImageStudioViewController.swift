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
    /// The colours behind an empty stage, and the picture they were taken from.
    var glow: (source: CGImage, image: UIImage)?
    /// What stands over the Studio until there is a machine to paint with.
    var firstPicture: FirstPictureView?
    let firstPictureLife = PaneLifetime()
    private var progressQueued = false

    var desk: ImageGenDesk { studio.desk }
    var slot: ImageGenSlot { studio.slot }
    var library: ImageLibrary { studio.library }
    var frames: StudioReferenceThumbs { intake.thumbs }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ImageGenSurface.title
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: ImageGenSurface.dismissTitle,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.leftBarButtonItem = menuItem
        navigationItem.titleView = pill
        menuItem.accessibilityLabel = ImageGenWords.moreTitle
        pill.addAction(UIAction { [weak self] _ in self?.presentMachine() }, for: .touchUpInside)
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
        guard !studio.isStaged else { return }
        studio.adoptDoor()
        studio.checkMachine()
        library.refresh()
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
            stage.restyle()
            firstPicture?.restyle()
            render(animated: false)
            box.restyle()
        }
        view.setNeedsLayout()
    }

    override var keys: [StudioKey] { StudioKey.allCases.filter { $0 != .imageLane && $0 != .videoLane } }

    /// The viewer, which stands over this screen without taking the focus from it, so it is asked here.
    private var viewer: ImageViewerViewController? { cover as? ImageViewerViewController }

    override func offers(_ key: StudioKey) -> Bool {
        if let viewer { return viewer.offers(key) }
        guard cover == nil else { return false }
        guard firstPicture == nil else { return key == .close }
        switch key {
        case .generate, .several: return canRender
        case .stop: return studio.isPainting || rewriting != nil
        case .enhance: return !(promptView.text ?? "").trimmed().isEmpty
        case .again:
            switch desk.stage {
            case .making, .failed: return true
            case .showing(let exhibit): return studio.hasWords(exhibit)
            case .empty: return canRender
            }
        case .save, .open, .editThis, .copy: return stood != nil
        case .remove: return desk.watched != nil || stood != nil
        case .previousTile, .nextTile: return !studio.entries.isEmpty
        case .close: return true
        case .imageLane, .videoLane: return false
        }
    }

    override func title(of key: StudioKey) -> String {
        guard key == .remove, let job = desk.watched else { return super.title(of: key) }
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
        case .imageLane, .videoLane: break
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
            }
        }
    }

    /// The machine in the bar, and the menu behind the circle beside it: start over, what was hidden,
    /// ask the shelf again, and the machine's own sheet. Starting over says beforehand what else goes
    /// with the stage (the words), and that every picture stays on the shelf.
    func updateChrome() {
        pill.apply(StudioMachineReading.image(studio.door), working: studio.isPainting)
        var items: [UIMenuElement] = []
        if desk.canStartOver || !(promptView.text ?? "").trimmed().isEmpty {
            items.append(
                UIAction(
                    title: ImageGenWords.startOver, subtitle: ImageGenWords.startOverHint,
                    image: UIImage(systemName: "arrow.counterclockwise"), attributes: .destructive
                ) { [weak self] _ in self?.startOver() })
        }
        items += shelfRows()
        items.append(
            UIAction(
                title: ImageGenLibraryWords.refresh, subtitle: library.line,
                image: UIImage(systemName: "arrow.clockwise")
            ) { [weak self] _ in
                Theme.Haptics.tap()
                self?.library.refresh()
            })
        items.append(
            UIAction(
                title: ImageGenMachineWords.title, image: UIImage(systemName: "desktopcomputer")
            ) { [weak self] _ in self?.presentMachine() })
        items.append(UIAction.explain(.imageStudio, from: self))
        menuItem.menu = UIMenu(
            title: ImageGenLibraryWords.heading(machine: library.machine), children: items)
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
