import MidgarCore
import TailscodeCore
import UIKit

/// One part of the app explained: what it is for, then its limits, each on a line of its own. The
/// part's screen opens it as a sheet and Settings pushes it, and it says the same in both.
@MainActor
final class FeatureGuideViewController: UIViewController {
    /// What the page offers under its words, where the way past a limit is a press.
    struct Offer {
        let title: String
        let symbol: String
        let action: @MainActor () -> Void
    }

    private let guide: FeatureGuide
    /// How the part stands now, over the words, such as how much of its memory a chat has used.
    private let standing: String?
    private let offer: Offer?
    /// What somebody new to the part would ask before they begin, over the words that are always there.
    private let answers: [FirstPictureAnswer]
    private let isSheet: Bool

    init(
        area: FeatureArea, standing: String? = nil, offer: Offer? = nil, answers: [FirstPictureAnswer] = [],
        isSheet: Bool = false
    ) {
        guide = area.guide
        self.answers = answers
        self.standing = standing ?? area.standing
        self.offer = offer
        self.isSheet = isSheet
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func present(
        _ area: FeatureArea, standing: String? = nil, offer: Offer? = nil, answers: [FirstPictureAnswer] = [],
        from presenter: UIViewController
    ) {
        Theme.Haptics.tap()
        MidgarLog.info("guide: opened \(area.rawValue)", category: .ui)
        let page = FeatureGuideViewController(area: area, standing: standing, offer: offer, answers: answers, isSheet: true)
        let nav = UINavigationController(rootViewController: page)
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(nav, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.largeTitleDisplayMode = .never
        title = guide.title
        if isSheet {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .close,
                primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
            let all = UIBarButtonItem(
                image: UIImage(systemName: "list.bullet"),
                primaryAction: UIAction { [weak self] _ in
                    self?.navigationController?.pushViewController(FeatureGuideListViewController(), animated: true)
                })
            all.accessibilityLabel = FeatureGuide.summary
            navigationItem.rightBarButtonItem = all
        }
        build()
    }

    private func build() {
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        let stack = UIStackView(arrangedSubviews: [head()])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.l
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        for answer in answers { stack.addArrangedSubview(block(answer)) }
        stack.addArrangedSubview(block(FeatureGuide.purposeHeading, rows: [text(guide.purpose)]))
        stack.addArrangedSubview(block(FeatureGuide.limitsHeading, rows: guide.limits.map(limit)))
        if let offer { stack.addArrangedSubview(button(offer)) }
        let rail = view.paddedReadableGuide()
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.l),
            stack.bottomAnchor.constraint(
                equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.xxl),
            stack.leadingAnchor.constraint(equalTo: rail.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: rail.trailingAnchor),
        ])
    }

    private func head() -> UIView {
        let icon = UIImageView(image: guide.area.tile.image(for: traitCollection))
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        let name = label(guide.title, font: Theme.Font.display(.title2, weight: .semibold))
        name.accessibilityTraits = .header
        let words = UIStackView(arrangedSubviews: [name])
        words.axis = .vertical
        words.spacing = 2
        if let standing {
            words.addArrangedSubview(
                label(standing, font: Theme.Ramp.font(.panelDetail), color: Theme.Color.secondaryLabel))
        }
        let row = UIStackView(arrangedSubviews: [icon, words])
        row.spacing = Theme.Spacing.m
        row.alignment = .center
        return row
    }

    private func block(_ answer: FirstPictureAnswer) -> UIView {
        let question = label(answer.question, font: Theme.Font.headline())
        question.accessibilityTraits = .header
        let words = UIStackView(arrangedSubviews: [question, text(answer.answer)])
        words.axis = .vertical
        words.spacing = Theme.Spacing.xs
        return words
    }

    private func block(_ heading: String, rows: [UIView]) -> UIView {
        let title = label(heading, font: Theme.Ramp.font(.panelDetail), color: Theme.Color.secondaryLabel)
        title.accessibilityTraits = .header
        let column = UIStackView(arrangedSubviews: rows)
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.isLayoutMarginsRelativeArrangement = true
        column.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Theme.Spacing.l, leading: Theme.Spacing.l, bottom: Theme.Spacing.l, trailing: Theme.Spacing.l)
        column.backgroundColor = Theme.Color.groupedSurface
        column.layer.cornerRadius = CGFloat(ChatChrome.Radius.card)
        column.layer.cornerCurve = .continuous
        let stack = UIStackView(arrangedSubviews: [title, column])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.s
        return stack
    }

    private func limit(_ words: String) -> UIView {
        let mark = UIImageView(
            image: UIImage(
                systemName: "minus",
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote).applying(
                    UIImage.SymbolConfiguration(weight: .bold))))
        mark.tintColor = Theme.Color.tertiaryLabel
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [mark, text(words)])
        row.spacing = Theme.Spacing.m
        row.alignment = .firstBaseline
        return row
    }

    private func text(_ words: String) -> UILabel { label(words, font: Theme.Font.body()) }

    private func label(_ words: String, font: UIFont, color: UIColor = Theme.Color.label) -> UILabel {
        let label = UILabel()
        label.text = words
        label.font = font
        label.textColor = color
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    private func button(_ offer: Offer) -> UIView {
        var look = UIButton.Configuration.filled()
        look.title = offer.title
        look.image = UIImage(systemName: offer.symbol)
        look.imagePadding = Theme.Spacing.s
        look.baseBackgroundColor = Theme.Color.accent
        look.baseForegroundColor = Theme.Color.onAccent
        look.cornerStyle = .capsule
        look.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20)
        return UIButton(
            configuration: look,
            primaryAction: UIAction { [weak self] _ in
                guard let self, self.isSheet else { return offer.action() }
                self.dismiss(animated: true, completion: offer.action)
            })
    }
}
