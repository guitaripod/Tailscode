import TailscodeCore
import UIKit

/// A page about the cloud, as a sheet no taller than what it says or as a page of Settings: words that scroll, and
/// at the foot what can be pressed, which never scrolls away.
@MainActor
class CloudPageViewController: UIViewController {
    let column = UIStackView()
    let foot = UIStackView()
    private let scroll = UIScrollView()
    private var following: NSKeyValueObservation?

    private static let margin: CGFloat = 20
    private static let sheetWidth: CGFloat = 460

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        foot.axis = .vertical
        foot.spacing = Theme.Spacing.xs
        for part in [scroll, column, foot] as [UIView] { part.translatesAutoresizingMaskIntoConstraints = false }
        scroll.addSubview(column)
        view.addSubview(scroll)
        view.addSubview(foot)
        let safe = view.safeAreaLayoutGuide
        let footToEdge = foot.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -Theme.Spacing.s)
        footToEdge.priority = .defaultHigh
        let widest = column.widthAnchor.constraint(lessThanOrEqualToConstant: 560)
        let fills = column.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Self.margin)
        fills.priority = .required - 1
        let bare = foot.heightAnchor.constraint(equalToConstant: 0)
        bare.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: foot.topAnchor, constant: -Theme.Spacing.s),
            column.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: topMargin),
            column.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.m),
            column.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            column.leadingAnchor.constraint(greaterThanOrEqualTo: scroll.contentLayoutGuide.leadingAnchor),
            column.trailingAnchor.constraint(lessThanOrEqualTo: scroll.contentLayoutGuide.trailingAnchor),
            fills, widest, footToEdge, bare,
            foot.bottomAnchor.constraint(lessThanOrEqualTo: safe.bottomAnchor),
            foot.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -Self.margin),
            foot.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            foot.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
        fill()
        following = scroll.observe(\.contentSize) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.settleHeight() }
        }
    }

    /// Puts the page together. Called once.
    func fill() {}

    /// What stands over the first word: the grabber on a bare sheet, and nothing under a bar.
    private var topMargin: CGFloat { navigationController == nil ? 30 : Theme.Spacing.m }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        settleHeight()
    }

    /// How tall the page is with nothing left to scroll to.
    private var wantedHeight: CGFloat {
        let bars = scroll.adjustedContentInset.top
        let feet = view.bounds.maxY - scroll.frame.maxY - view.safeAreaInsets.bottom
        return ceil(scroll.contentSize.height + bars + max(0, feet))
    }

    private var settled: CGFloat = 0

    /// Has the sheet follow its words: a price that arrived or a text size that changed is no reason to scroll.
    private func settleHeight() {
        guard navigationController == nil, view.window != nil, let sheet = sheetPresentationController,
            wantedHeight != settled
        else { return }
        settled = wantedHeight
        sheet.animateChanges { sheet.invalidateDetents() }
        preferredContentSize = CGSize(width: Self.sheetWidth, height: settled)
    }

    /// Shows a page as a sheet as tall as it needs to be, over whatever stands in front.
    func rise(over presenter: UIViewController) {
        if let sheet = sheetPresentationController {
            let fitted = UISheetPresentationController.Detent.custom(identifier: .init("words")) { [weak self] context in
                guard let settled = self?.settled, settled > 0 else { return context.maximumDetentValue * 0.6 }
                return min(settled, context.maximumDetentValue)
            }
            sheet.detents = [fitted]
            sheet.prefersGrabberVisible = true
        }
        preferredContentSize = CGSize(width: Self.sheetWidth, height: 620)
        guard let studio = presenter as? StudioScreen else { return presenter.frontmostPresented.present(self, animated: true) }
        studio.raise(self)
    }

    /// The name of a sheet with the way out beside it. A page of Settings has both in its bar.
    func head(_ name: String) {
        guard navigationController == nil else {
            title = name
            navigationItem.largeTitleDisplayMode = .never
            return
        }
        let title = headline(name)
        let close = UIButton(type: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        close.setContentCompressionResistancePriority(.required, for: .horizontal)
        close.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [title, close])
        row.alignment = .top
        row.spacing = Theme.Spacing.m
        column.addArrangedSubview(row)
    }

    func headline(_ words: String) -> UILabel {
        let title = label(words, .cardTitle)
        title.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 24, weight: .bold))
        title.accessibilityTraits = .header
        return title
    }

    func label(_ text: String?, _ role: TypeRole, _ color: UIColor = Theme.Color.label) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        label.font = Theme.Ramp.font(role)
        label.textColor = color
        label.text = text
        return label
    }

    /// A small text button, for what is there and not asked for.
    func quiet(_ title: String, color: UIColor = Theme.Color.accent, _ act: @escaping @MainActor () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.baseForegroundColor = color
        configuration.titleAlignment = .center
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var next = attributes
            next.font = Theme.Ramp.font(.panelLabel)
            return next
        }
        return UIButton(configuration: configuration, primaryAction: UIAction { _ in act() })
    }

    /// The two pages of the web a cloud page speaks of, beside each other or, in large type, one under the other.
    func links() -> UIView {
        let links = UIStackView(
            arrangedSubviews: [(CloudWords.privacy, ProPlans.privacyURL), (CloudWords.rules, CloudPlans.rulesURL)].map {
                ProPlanButtons.link($0, color: Theme.Color.secondaryLabel).opening($1)
            })
        let isLarge = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        links.axis = isLarge ? .vertical : .horizontal
        links.spacing = isLarge ? 0 : Theme.Spacing.m
        let row = UIStackView(arrangedSubviews: [links])
        row.axis = .vertical
        row.alignment = .center
        return row
    }

    /// The ground a group of lines stands on.
    func card(_ views: [UIView], spacing: CGFloat = Theme.Spacing.s) -> UIStackView {
        let card = UIStackView(arrangedSubviews: views)
        card.axis = .vertical
        card.spacing = spacing
        card.isLayoutMarginsRelativeArrangement = true
        card.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
        card.backgroundColor = Theme.Color.groupedSurface
        card.layer.cornerRadius = Theme.Radius.bubble
        card.layer.cornerCurve = .continuous
        return card
    }

    /// The mark of a row, as wide as every other of its column.
    func mark(_ symbol: String, _ role: TypeRole = .panelTitle) -> UIImageView {
        let mark = UIImageView(
            image: UIImage(
                systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: Theme.Ramp.font(role), scale: .medium)))
        mark.tintColor = Theme.Color.accent
        mark.contentMode = .center
        mark.isAccessibilityElement = false
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)
        mark.widthAnchor.constraint(equalToConstant: UIFontMetrics.default.scaledValue(for: 28)).isActive = true
        return mark
    }
}
