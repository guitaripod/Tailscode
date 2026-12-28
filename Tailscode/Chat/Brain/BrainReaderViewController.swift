import TailscodeCore
import UIKit

/// The account of a turn on a phone: the agent's words, its plan, what it did and what came of it,
/// in the sheet a person pulls up from the open Ironwit. The transcript underneath never holds a
/// scroller of its own; reading at length is the sheet's, which is a page of its own that a swipe
/// puts away, so a long account is never a box inside the page the person is scrolling.
///
/// It is a whole screen from the start, because a half one grew under the finger that meant to
/// scroll it. The page of a whole turn carries the turn's filters and its search; the page of a
/// stage carries the stage's words and the way to the stages beside it.
@MainActor
final class BrainReaderViewController: UIViewController {
    /// What the sheet is of when it is a stage of the turn in short: the model's words for it and
    /// what the turn counts there.
    struct Heading {
        var title: String
        var detail: String
        var hasPrevious = false
        var hasNext = false
    }

    private let account: BrainAccountView
    private let focus: String?
    private var lastWidth: CGFloat = 0
    private var hasShownFocus = false
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let buttons = UIStackView()
    private lazy var previous = button("chevron.up", Localized.text("Previous stage")) { [weak self] in self?.onStage?(-1) }
    private lazy var following = button("chevron.down", Localized.text("Next stage")) { [weak self] in self?.onStage?(1) }
    private lazy var folds = button("rectangle.expand.vertical", NeuralFolds.openAllLabel) { [weak self] in
        self?.onFolds?()
    }
    private lazy var close = button("xmark", Localized.text("Close")) { [weak self] in self?.dismiss(animated: true) }

    /// The turn's filters and search, on the page of a whole turn.
    let bar: BrainListHeader?
    let chips = BrainFilterBar()

    /// Whether the step the sheet begins at was asked for by name, so its line and its card open.
    var opensFocus = false

    var heading: Heading? {
        didSet { if isViewLoaded { showHeading() } }
    }

    /// Called when the sheet has gone, however it went.
    var onDismiss: (() -> Void)?
    /// Called with the sheet's width whenever it changes, so the account can be set for it.
    var onLayout: ((Double) -> Void)?
    /// Opens every work line, or folds them all.
    var onFolds: (() -> Void)?
    /// Goes to the stage before or after this one.
    var onStage: ((Int) -> Void)?

    init(account: BrainAccountView, focus: String?, showsFilters: Bool) {
        self.account = account
        self.focus = focus
        bar = showsFilters ? BrainListHeader() : nil
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        view.accessibilityLabel = Localized.text("Ironwit")
        view.addSubview(account)
        if let bar {
            bar.showsFailed = false
            bar.opensAccount = false
            bar.setLeading(chips)
            view.addSubview(bar)
        }
        titleLabel.numberOfLines = 2
        titleLabel.accessibilityTraits = .header
        detailLabel.numberOfLines = 2
        view.addSubview(titleLabel)
        view.addSubview(detailLabel)
        buttons.spacing = 8
        view.addSubview(buttons)
        showHeading()
        if let sheet = sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersEdgeAttachedInCompactHeight = true
            sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = true
        }
    }

    /// Says what the page is of, and which buttons that gives it.
    private func showHeading() {
        titleLabel.isHidden = heading == nil
        detailLabel.isHidden = heading == nil
        if let heading {
            titleLabel.attributedText = NSAttributedString(
                string: heading.title, attributes: BrainType.attributes(traitCollection, .headline, color: Theme.Color.label))
            detailLabel.attributedText = NSAttributedString(
                string: heading.detail, attributes: BrainType.attributes(traitCollection, .rowStamp, color: Theme.Color.secondaryLabel))
        }
        let walks = heading.map { $0.hasPrevious || $0.hasNext } ?? false
        previous.isEnabled = heading?.hasPrevious ?? false
        following.isEnabled = heading?.hasNext ?? false
        let wanted = (walks ? [previous, following] : []) + [folds, close]
        if buttons.arrangedSubviews != wanted {
            for view in buttons.arrangedSubviews { view.removeFromSuperview() }
            for view in wanted { buttons.addArrangedSubview(view) }
        }
        account.showsHeader = heading == nil
        account.pageButtons = heading == nil ? CGSize(width: buttonsWidth, height: Self.buttonSide) : .zero
        view.setNeedsLayout()
    }

    /// Says on the button what a press on it does now.
    func showFolds(anyOpen: Bool) {
        folds.configuration?.image = Self.symbol(anyOpen ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
        folds.accessibilityLabel = anyOpen ? NeuralFolds.foldAllLabel : NeuralFolds.openAllLabel
    }

    private static let buttonSide: CGFloat = 36

    private var buttonsWidth: CGFloat {
        let count = CGFloat(buttons.arrangedSubviews.count)
        return count * Self.buttonSide + max(0, count - 1) * buttons.spacing
    }

    private static func symbol(_ name: String) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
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
        made.widthAnchor.constraint(equalToConstant: Self.buttonSide).isActive = true
        made.heightAnchor.constraint(equalToConstant: Self.buttonSide).isActive = true
        return made
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        var top = view.safeAreaInsets.top + 20
        let width = view.bounds.width
        buttons.frame = CGRect(x: width - 14 - buttonsWidth, y: top - 4, width: buttonsWidth, height: Self.buttonSide)
        if heading != nil {
            let beside = max(buttons.frame.minX - 18 - 12, 80)
            let title = titleLabel.sizeThatFits(CGSize(width: beside, height: .greatestFiniteMagnitude))
            titleLabel.frame = CGRect(x: 18, y: top, width: beside, height: ceil(title.height))
            let under = max(titleLabel.frame.maxY + 4, titleLabel.frame.maxY)
            let detail = detailLabel.sizeThatFits(CGSize(width: beside, height: .greatestFiniteMagnitude))
            detailLabel.frame = CGRect(x: 18, y: under, width: beside, height: ceil(detail.height))
            top = max(detailLabel.frame.maxY, buttons.frame.maxY) + 8
        }
        let foot = view.bounds.height
        account.pageInset = view.safeAreaInsets.bottom
        account.pageBar = bar
        account.frame = CGRect(x: 0, y: top, width: width, height: max(0, foot - top))
        if abs(lastWidth - width) > 0.5 {
            lastWidth = width
            onLayout?(Double(width))
        }
        view.bringSubviewToFront(buttons)
        guard !hasShownFocus, account.frame.height > 0 else { return }
        hasShownFocus = true
        account.layoutIfNeeded()
        guard let focus else { return }
        if opensFocus { account.visit(focus) }
        account.reveal(step: focus, animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        #if DEBUG
            ScrollBench.startIfAsked(.sheet, on: account.scroller)
        #endif
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        account.removeFromSuperview()
        onDismiss?()
    }

    override func accessibilityPerformEscape() -> Bool {
        dismiss(animated: true)
        return true
    }
}

/// A round button of the page's head, which a thumb finds past its edge.
private final class ReaderButton: UIButton {
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -4, dy: -6).contains(point)
    }
}
