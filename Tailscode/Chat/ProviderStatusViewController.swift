import MidgarCore
import TailscodeCore
import UIKit

/// What the chat's provider says on its own status page, opened from the banner over the chat:
/// the company's headline on a card toned by how bad it is, the parts of the page this chat runs
/// through with their states, and the company's newest updates in its own words. Try again leads
/// when a turn has failed; otherwise the news can be put away until the page says something new.
@MainActor
final class ProviderStatusViewController: UIViewController {
    private let outage: ProviderOutage
    private let failed: Bool
    private let onRetry: () -> Void
    private let onPutAway: () -> Void
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private static let shownUpdates = 4

    init(outage: ProviderOutage, failed: Bool, onRetry: @escaping () -> Void, onPutAway: @escaping () -> Void) {
        self.outage = outage
        self.failed = failed
        self.onRetry = onRetry
        self.onPutAway = onPutAway
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    static func present(
        from host: UIViewController, outage: ProviderOutage, failed: Bool, onRetry: @escaping () -> Void,
        onPutAway: @escaping () -> Void
    ) {
        guard host.presentedViewController == nil else { return }
        let nav = UINavigationController(
            rootViewController: ProviderStatusViewController(
                outage: outage, failed: failed, onRetry: onRetry, onPutAway: onPutAway))
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        host.present(nav, animated: true)
    }

    static func color(_ tone: StatusTone) -> UIColor {
        switch tone {
        case .fine: return Theme.Color.success
        case .quiet: return Theme.Color.info
        case .attention: return Theme.Color.warning
        case .danger: return Theme.Color.danger
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        title = String(localized: "\(outage.page.company) status")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        layOut()
        content.addArrangedSubview(hero())
        if !outage.parts.isEmpty { content.addArrangedSubview(parts()) }
        if let incident = outage.incident, !incident.updates.isEmpty {
            content.addArrangedSubview(timeline(incident))
        }
        content.addArrangedSubview(link())
        MidgarLog.info(
            "provider status opened: \(outage.page.rawValue) \(outage.health) failed=\(failed)", category: .ui)
    }

    private func layOut() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        view.addSubview(scroll)
        content.axis = .vertical
        content.spacing = Theme.Spacing.m
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)

        let primary =
            failed
            ? PrimaryButton(title: String(localized: "Try again"))
            : SecondaryButton(title: String(localized: "Hide until it changes")) as UIButton
        primary.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.tap()
                let act = self.failed ? self.onRetry : self.onPutAway
                self.dismiss(animated: true, completion: act)
            }, for: .touchUpInside)
        primary.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(primary)

        let guide = scroll.contentLayoutGuide
        let safe = view.safeAreaLayoutGuide
        let readable = view.readableContentGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: primary.topAnchor, constant: -Theme.Spacing.s),

            primary.leadingAnchor.constraint(equalTo: readable.leadingAnchor),
            primary.trailingAnchor.constraint(equalTo: readable.trailingAnchor),
            primary.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -Theme.Spacing.m),

            content.topAnchor.constraint(equalTo: guide.topAnchor, constant: Theme.Spacing.s),
            content.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -Theme.Spacing.l),
            content.leadingAnchor.constraint(equalTo: readable.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: readable.trailingAnchor),
        ])
    }

    private func label(_ text: String, role: TypeRole, color: UIColor, lines: Int = 0) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(role)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = lines
        return label
    }

    private func card(_ views: [UIView], tint: UIColor? = nil) -> UIView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = Theme.Spacing.s
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = .init(
            top: Theme.Spacing.m, leading: Theme.Spacing.l, bottom: Theme.Spacing.m, trailing: Theme.Spacing.l)
        stack.backgroundColor = tint.map { $0.withAlphaComponent(0.10) } ?? Theme.Color.groupedSurface
        stack.layer.cornerRadius = Theme.Radius.card
        stack.layer.cornerCurve = .continuous
        stack.clipsToBounds = true
        guard let tint else { return stack }
        let edge = UIView()
        edge.backgroundColor = tint
        edge.translatesAutoresizingMaskIntoConstraints = false
        stack.addSubview(edge)
        NSLayoutConstraint.activate([
            edge.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            edge.topAnchor.constraint(equalTo: stack.topAnchor),
            edge.bottomAnchor.constraint(equalTo: stack.bottomAnchor),
            edge.widthAnchor.constraint(equalToConstant: 4),
        ])
        return stack
    }

    /// The company and the state as a pill over the headline, and when it began and last moved.
    private func hero() -> UIView {
        let tint = Self.color(outage.tone)
        let company = label(outage.page.company.uppercased(), role: .sectionLabel, color: Theme.Color.secondaryLabel, lines: 1)
        let pill = PaddedLabel(text: outage.stateWords, color: tint)
        let top = UIStackView(arrangedSubviews: [company, UIView(), pill])
        top.alignment = .center
        top.spacing = Theme.Spacing.s
        let headline = label(outage.headline, role: .headline, color: Theme.Color.label)
        headline.accessibilityTraits = .header
        let stage = label(
            [outage.stageLine(), outage.sinceLine()].compactMap { $0 }.joined(separator: " · "),
            role: .panelFootnote, color: Theme.Color.secondaryLabel)
        let card = card([top, headline, stage], tint: tint)
        (card as? UIStackView)?.setCustomSpacing(Theme.Spacing.xs, after: headline)
        card.isAccessibilityElement = true
        card.accessibilityLabel = [outage.page.company, outage.stateWords, outage.headline, stage.text ?? ""]
            .joined(separator: ". ")
        return card
    }

    private func parts() -> UIView {
        var rows: [UIView] = [
            label(String(localized: "What this chat runs through"), role: .panelLabel, color: Theme.Color.label)
        ]
        for part in outage.parts {
            let tint = Self.color(part.health.tone)
            let dot = UIView()
            dot.backgroundColor = tint
            dot.layer.cornerRadius = 4
            dot.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8),
            ])
            let name = label(part.name, role: .panelDetail, color: Theme.Color.label, lines: 2)
            let state = label(part.health.words, role: .panelDetail, color: tint, lines: 1)
            state.textAlignment = .right
            state.setContentCompressionResistancePriority(.required, for: .horizontal)
            state.setContentHuggingPriority(.required, for: .horizontal)
            let row = UIStackView(arrangedSubviews: [dot, name, state])
            row.alignment = .center
            row.spacing = Theme.Spacing.s
            row.isAccessibilityElement = true
            row.accessibilityLabel = "\(part.name), \(part.health.words)"
            rows.append(row)
        }
        return card(rows)
    }

    /// The company's own words, newest first, on a rail coloured for the newest.
    private func timeline(_ incident: StatusReport.Incident) -> UIView {
        var rows: [UIView] = [
            label(String(localized: "From \(outage.page.company)"), role: .panelLabel, color: Theme.Color.label)
        ]
        for (index, update) in incident.updates.prefix(Self.shownUpdates).enumerated() {
            let phase = label(
                ProviderOutage.phaseWords(update.phase) ?? String(localized: "Update"), role: .panelLabel,
                color: Theme.Color.label, lines: 1)
            let when = label(ProviderOutage.ago(update.at), role: .panelFootnote, color: Theme.Color.tertiaryLabel, lines: 1)
            when.setContentCompressionResistancePriority(.required, for: .horizontal)
            when.setContentHuggingPriority(.required, for: .horizontal)
            let head = UIStackView(arrangedSubviews: [phase, when])
            head.alignment = .firstBaseline
            head.spacing = Theme.Spacing.s
            let body = label(update.body, role: .panelDetail, color: Theme.Color.secondaryLabel)
            let text = UIStackView(arrangedSubviews: [head, body])
            text.axis = .vertical
            text.spacing = 2
            let rail = UIView()
            rail.backgroundColor = index == 0 ? Self.color(outage.tone) : Theme.Color.separator
            rail.layer.cornerRadius = 1
            rail.translatesAutoresizingMaskIntoConstraints = false
            rail.widthAnchor.constraint(equalToConstant: 2).isActive = true
            let row = UIStackView(arrangedSubviews: [rail, text])
            row.alignment = .fill
            row.spacing = Theme.Spacing.m
            row.isAccessibilityElement = true
            row.accessibilityLabel = "\(phase.text ?? ""), \(when.text ?? ""). \(update.body)"
            rows.append(row)
        }
        let card = card(rows)
        (card as? UIStackView)?.spacing = Theme.Spacing.m
        return card
    }

    private func link() -> UIView {
        var config = UIButton.Configuration.plain()
        config.title = String(localized: "Open \(outage.page.host)")
        config.image = UIImage(systemName: "arrow.up.right")
        config.imagePlacement = .trailing
        config.imagePadding = Theme.Spacing.xs
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        config.baseForegroundColor = Theme.Color.accent
        config.contentInsets = .init(top: Theme.Spacing.s, leading: 0, bottom: Theme.Spacing.s, trailing: 0)
        let url = outage.link
        let button = UIButton(
            configuration: config, primaryAction: UIAction { _ in UIApplication.shared.open(url) })
        button.contentHorizontalAlignment = .leading
        return button
    }

    /// A state's name in a rounded outline of its own colour.
    private final class PaddedLabel: UILabel {
        init(text: String, color: UIColor) {
            super.init(frame: .zero)
            self.text = text
            font = Theme.Ramp.font(.badge)
            adjustsFontForContentSizeCategory = true
            textColor = color
            layer.borderColor = color.withAlphaComponent(0.5).cgColor
            layer.borderWidth = 1
            layer.cornerCurve = .continuous
            setContentCompressionResistancePriority(.required, for: .horizontal)
            setContentHuggingPriority(.required, for: .horizontal)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var intrinsicContentSize: CGSize {
            let size = super.intrinsicContentSize
            return CGSize(width: size.width + 18, height: size.height + 6)
        }

        override func drawText(in rect: CGRect) {
            super.drawText(in: rect.insetBy(dx: 9, dy: 3))
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            layer.cornerRadius = bounds.height / 2
        }
    }
}
