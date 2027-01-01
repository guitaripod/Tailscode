import TailscodeCore
import UIKit

/// A turn's page on a phone, pulled up over the chat from its Ironwit. It opens on the turn in
/// short (`BriefView`): what it is for, what is happening, what came of it and the story by
/// stages. The turn step by step, drawn by the chat's own cells with the filters and the search,
/// is the other side of the switch at its foot, where a thumb is, and every row of the first side
/// is a way to its place in the second.
///
/// It is a whole screen from the start, because a half one grew under the finger that meant to
/// scroll it, and the transcript underneath never holds a scroller of its own.
@MainActor
final class BrainReaderViewController: UIViewController {
    let brief = BriefView()
    /// The filters and the search of the steps.
    let bar = BrainListHeader()
    let chips = BrainFilterBar()

    private(set) var showsSteps = false
    /// The stage the page opens at; nil for its top.
    var startStage: Int?
    private var awaitedStep: String?

    private let account: BrainAccountView
    private var lastWidth: CGFloat = 0
    private let pill = BrainChipLabel()
    private let vitals = UILabel()
    private let sides = UISegmentedControl()
    private let sidesGlass = Theme.Glass.view(interactive: true)
    private let fade = BriefFootFade()
    private lazy var folds = button("rectangle.expand.vertical", NeuralFolds.openAllLabel) { [weak self] in
        self?.onFolds?()
    }
    private lazy var close = button("xmark", Localized.text("Close")) { [weak self] in self?.dismiss(animated: true) }
    private lazy var write = writeButton()

    /// Called when the sheet has gone, however it went.
    var onDismiss: (() -> Void)?
    /// Called with the sheet's width whenever it changes, so the account can be set for it.
    var onLayout: ((Double) -> Void)?
    /// Opens every work line, or folds them all.
    var onFolds: (() -> Void)?
    /// The page went to its other side.
    var onMode: (() -> Void)?
    /// The page is to go away for the message box.
    var onWrite: (() -> Void)?

    init(account: BrainAccountView) {
        self.account = account
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        view.accessibilityLabel = Localized.text("Ironwit")
        account.showsHeader = false
        bar.showsFailed = false
        bar.opensAccount = false
        bar.setLeading(chips)
        vitals.adjustsFontForContentSizeCategory = true
        vitals.lineBreakMode = .byTruncatingTail
        sides.insertSegment(withTitle: NeuralGistWords.title, at: 0, animated: false)
        sides.insertSegment(withTitle: Localized.text("Every step"), at: 1, animated: false)
        sides.selectedSegmentIndex = showsSteps ? 1 : 0
        sides.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.selection()
                self.turn(toSteps: self.sides.selectedSegmentIndex == 1)
            }, for: .valueChanged)
        sidesGlass.layer.cornerRadius = Self.footHeight / 2
        sidesGlass.layer.cornerCurve = .continuous
        sidesGlass.clipsToBounds = true
        sidesGlass.contentView.addSubview(sides)
        for part in [brief, account, bar, fade, sidesGlass, write, pill, vitals, folds, close] { view.addSubview(part) }
        showSide()
        if let sheet = sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
        }
    }

    // MARK: Sides

    /// Has the page open on the steps, at one of them when there is one.
    func start(atStep step: String?) {
        showsSteps = true
        awaitedStep = step
    }

    /// Goes to a step in the turn step by step.
    func showStep(_ step: String?) {
        Theme.Haptics.selection()
        awaitedStep = step
        turn(toSteps: true)
    }

    /// Opens the search, which is the steps'.
    func search() {
        turn(toSteps: true)
        bar.focusSearch()
    }

    func turn(toSteps: Bool) {
        if toSteps != showsSteps {
            showsSteps = toSteps
            bar.endSearch()
            if !UIAccessibility.isReduceMotionEnabled, view.window != nil {
                UIView.transition(with: view, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                    self.showSide()
                }
            } else {
                showSide()
            }
            onMode?()
            view.layoutIfNeeded()
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
        }
        visitAwaited()
    }

    private func showSide() {
        sides.selectedSegmentIndex = showsSteps ? 1 : 0
        brief.isHidden = showsSteps
        account.isHidden = !showsSteps
        bar.isHidden = !showsSteps
        folds.isHidden = !showsSteps
        view.setNeedsLayout()
    }

    private func visitAwaited() {
        guard showsSteps, let step = awaitedStep, account.frame.height > 0 else { return }
        awaitedStep = nil
        account.layoutIfNeeded()
        account.visit(step)
        account.reveal(step: step, animated: false)
    }

    // MARK: Head

    /// Who is at it and how it stands: the verdict, the model, how long, and what it cost.
    func showHead(_ header: NeuralAccount.Header, vitals now: NeuralAccount.Vitals) {
        pill.set(
            text: header.pillWord.uppercased(), tone: BrainCanvas.tone(header.tone, face: header.face),
            symbol: BrainCanvas.symbol(for: header.verdict))
        let named = header.family == nil ? nil : header.speaker
        let words = [named, now.elapsedWords, header.costUSD.map(Money.approximate)].compactMap { $0 }
            .joined(separator: " \u{00B7} ")
        vitals.attributedText = NSAttributedString(
            string: words, attributes: Theme.Ramp.attributes(.rowStamp, color: Theme.Color.secondaryLabel))
        pill.isAccessibilityElement = true
        pill.accessibilityLabel = Localized.text("%1$@, %2$@", header.pillWord, words)
        vitals.isAccessibilityElement = false
        if isViewLoaded { view.setNeedsLayout() }
    }

    /// Says on the button what a press on it does now.
    func showFolds(anyOpen: Bool) {
        folds.configuration?.image = Self.symbol(anyOpen ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
        folds.accessibilityLabel = anyOpen ? NeuralFolds.foldAllLabel : NeuralFolds.openAllLabel
    }

    private static let buttonSide: CGFloat = 36
    private static let footHeight: CGFloat = 50

    private static func symbol(_ name: String, size: CGFloat = 13) -> UIImage? {
        BrainCanvas.image(name, size: size)
    }

    private func button(_ symbol: String, _ label: String, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.gray()
        configuration.image = Self.symbol(symbol)
        configuration.cornerStyle = .capsule
        configuration.contentInsets = .zero
        configuration.baseForegroundColor = Theme.Color.label
        configuration.baseBackgroundColor = Theme.Color.secondaryBackground
        let made = ReaderButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        made.accessibilityLabel = label
        return made
    }

    private func writeButton() -> UIButton {
        var configuration = Theme.Glass.buttonConfiguration()
        configuration.image = Self.symbol("square.and.pencil", size: 17)
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = Theme.Color.label
        let made = UIButton(
            configuration: configuration, primaryAction: UIAction { [weak self] _ in
                Theme.Haptics.tap()
                self?.onWrite?()
            })
        made.accessibilityLabel = Localized.text("Write a message")
        return made
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        let bottom = view.bounds.height
        let top = view.safeAreaInsets.top + 20
        let side = Self.buttonSide
        close.frame = CGRect(x: width - 16 - side, y: top, width: side, height: side)
        folds.frame = close.frame.offsetBy(dx: -side - 8, dy: 0)
        let chip = pill.intrinsicContentSize
        pill.frame = CGRect(x: 20, y: top + (side - chip.height) / 2, width: chip.width, height: chip.height)
        let edge = (folds.isHidden ? close : folds).frame.minX - 8
        vitals.frame = CGRect(x: pill.frame.maxX + 10, y: top, width: max(0, edge - pill.frame.maxX - 10), height: side)

        let foot = Self.footHeight
        let footTop = bottom - max(view.safeAreaInsets.bottom, 12) - foot
        write.frame = CGRect(x: width - 16 - foot, y: footTop, width: foot, height: foot)
        sidesGlass.frame = CGRect(x: 16, y: footTop, width: min(write.frame.minX - 10 - 16, 420), height: foot)
        sides.frame = sidesGlass.bounds.insetBy(dx: 4, dy: 4)
        fade.frame = CGRect(x: 0, y: footTop - 28, width: width, height: bottom - footTop + 28)

        let start = top + side + 10
        let body = CGRect(x: 0, y: start, width: width, height: max(0, bottom - start))
        let covered = bottom - footTop + 12
        brief.frame = body
        brief.bottomInset = covered
        account.pageInset = covered
        account.pageBar = bar
        account.frame = body
        if abs(lastWidth - width) > 0.5 {
            lastWidth = width
            onLayout?(Double(width))
        }
        for part in [fade, sidesGlass, write] { view.bringSubviewToFront(part) }
        guard body.height > 0 else { return }
        if let stage = startStage {
            startStage = nil
            brief.layoutIfNeeded()
            brief.open(stage: stage)
        }
        visitAwaited()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
            ScrollBench.startIfAsked(.sheet, on: showsSteps ? account.scroller : brief.list)
        #endif
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        account.isHidden = false
        account.removeFromSuperview()
        onDismiss?()
    }

    override func accessibilityPerformEscape() -> Bool {
        dismiss(animated: true)
        return true
    }

    #if DEBUG
        /// Scrolls the side that is showing, for a debug walk.
        func walk(to offset: CGFloat) {
            (showsSteps ? account.scroller : brief.list).setContentOffset(CGPoint(x: 0, y: offset), animated: false)
        }
    #endif
}

/// The page going quiet behind the controls at its foot.
private final class BriefFootFade: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: BriefFootFade, _) in
            view.paint()
        }
        paint()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        paint()
    }

    private func paint() {
        let ground = Theme.Color.background.resolvedColor(with: traitCollection)
        (layer as? CAGradientLayer)?.colors = [ground.withAlphaComponent(0).cgColor, ground.withAlphaComponent(0.92).cgColor]
    }
}

/// A round button of the page's head, which a thumb finds past its edge.
private final class ReaderButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -4, dy: -6).contains(point)
    }
}
