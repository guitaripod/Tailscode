import MidgarCore
import TailscodeCore
import UIKit

/// Asking for a video, and watching it be made.
///
/// The screen has the same anatomy as the image studio's, because it is the same machine making
/// the other thing: the stage owns the screen — the machine's own sketch of the clip while it
/// renders, the clip playing in the rectangle the sketch used when it lands — with the verbs that
/// get a clip out under it, the shelf of clips already made under those, and at the foot the brief
/// written like a sentence: what to start from, the words, how, go.
///
/// Everything on it is `ForgeBoard`'s and `ForgeJob`'s: every word, which settings walk, what the
/// button says it would do, how far each pass is. The controller draws them and does the things a
/// board cannot — open a text box, put a clip on screen, hand a picture to the render.
///
/// The render itself is `ForgeRunner`'s, not this screen's: a clip is minutes of another machine's
/// card, and a phone goes in a pocket halfway through. Backing out and coming back finds the same
/// render exactly where it was.
@MainActor
final class VideoForgeViewController: StudioScreen {
    enum StripItem: Hashable {
        case job
        case clip(String)
        case note
    }

    let runner = ForgeRunner.shared
    let player = ClipPlayerView()
    let rack = StudioRack(name: ForgeWords.recentTitle)
    var stripSource: UICollectionViewDiffableDataSource<Int, StripItem>!
    lazy var sideBar = StudioSideBar(rooms: [
        UIBarButtonItem(
            title: ForgeField.endpoint.label, image: UIImage(systemName: "desktopcomputer"),
            primaryAction: UIAction { [weak self] _ in self?.openRenderer() })
    ])
    var appliedChips: String?
    var beforeEnhance: String?
    var renderPending = false
    let enhancement = PromptEnhancementController()
    weak var enhanceOverlay: PromptEnhanceOverlay?
    var intake: ImageReferenceIntake!

    var stageEntry: ForgeEntry?
    var stageClip: (asset: ForgeAsset, url: URL)?
    var stageFailure: String?
    var locating: Task<Void, Never>?
    /// Bumped by everything that decides what the stage is on. An answer to an earlier question —
    /// the renderer confirming a file two taps ago — arrives after the person has moved on, and is
    /// only believed while its number is still the latest.
    var stageTicket = 0
    var peeking: Task<Void, Never>?
    /// What is being done with a clip that is still coming, so a second press is not a second copy.
    var fetching: Set<String> = []
    var seedReused = false
    var framesAsked: Set<String> = []
    var stripStamp: String?
    var revealed: String?
    var muted = true
    var sketchFrame: ImageGenPreviewFrame?
    var sketchImage: UIImage?
    var decoding: Task<Void, Never>?
    var clock: Task<Void, Never>?
    var wasRendering = false
    /// The clip whose render was watched to its end and which has not come through yet, and the frame it does so on.
    var arriving: String?
    var firstFrame: UIImage?
    /// Whether the empty stage was last drawn for a box with words in it.
    var framedWords = false

    override var awaitsArrival: Bool { stage.state.isWorking }

    var board: ForgeBoard { runner.board }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ForgeSurface.title
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: ForgeSurface.dismissTitle,
            primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.leftBarButtonItem = menuItem
        navigationItem.titleView = pill
        menuItem.accessibilityLabel = ImageGenWords.moreTitle
        pill.addAction(UIAction { [weak self] _ in self?.openChecklist() }, for: .touchUpInside)
        intake = ImageReferenceIntake(
            presenter: self,
            deliver: { [weak self] path in self?.runner.start(from: .file(path)) },
            refuse: { [weak self] words in self?.notice(words) },
            hasGallery: { [weak self] in self?.galleryIsHere ?? false },
            onLibrary: { [weak self] in self?.presentLibraryPicker() })
        configureStage()
        configureStripSource()
        configureDock()
        VerticalBar.observe(self) { [weak self] forge in self?.refreshSideBar() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(boardDidChange), name: ForgeRunner.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(boardDidChange), name: ImageStudio.didChange, object: nil)
        wasRendering = runner.isRendering
        setPrompt(board.recipe.prompt)
        render(animated: false)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        room.isBare = board.history.isEmpty && !runner.isRendering
        room.arrange()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        refreshSideBar()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshSideBar()
        guard !runner.isRendering else { return }
        runner.prepare()
        ImageStudio.shared.library.refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("forge", feature: true)
        acknowledgeFailureIfShown()
        #if DEBUG
            scrollForVerification()
        #endif
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            stage.restyle()
            render(animated: false)
            box.restyle()
        }
    }

    override var keys: [StudioKey] {
        [.generate, .stop, .enhance, .editThis, .previousTile, .nextTile, .open, .save, .remove, .close]
    }

    /// While a clip renders the stage is the render's, and what is done to a clip waits for it.
    override func offers(_ key: StudioKey) -> Bool {
        guard cover == nil else { return false }
        let standsThere = !runner.isRendering && stageEntry != nil
        switch key {
        case .generate: return !runner.isRendering && canSend
        case .stop: return runner.isRendering
        case .enhance: return !runner.enhancing && !(promptView.text ?? "").trimmed().isEmpty
        case .previousTile, .nextTile: return !runner.isRendering && !board.history.isEmpty
        case .open, .save: return standsThere && stageClip != nil
        case .editThis: return standsThere && stageClip != nil && stageEntry.map(board.canContinue) == true
        case .remove: return standsThere
        case .close: return true
        case .several, .again, .imageLane, .videoLane, .copy: return false
        }
    }

    override func title(of key: StudioKey) -> String {
        switch key {
        case .save: return super.title(of: key)
        default: return key.clipTitle
        }
    }

    override func perform(_ key: StudioKey) {
        switch key {
        case .generate: renderTapped()
        case .stop: runner.stop()
        case .enhance: enhancePressed()
        case .previousTile: walk(-1)
        case .nextTile: walk(1)
        case .open: player.togglePlaying()
        case .save: stageEntry.map(save)
        case .editThis: stageEntry.map(continueIt)
        case .remove: stageEntry.map(takeOff)
        case .close: escape()
        case .several, .again, .imageLane, .videoLane, .copy: break
        }
    }
}
