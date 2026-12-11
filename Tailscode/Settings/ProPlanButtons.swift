import MidgarCommerce
import TailscodeCore
import UIKit

/// The plans at the foot of the Pro sheet (`ProPlans`): by the year, with what that comes to said under its button, then
/// one payment, which for a copy from before 2.0 is the unlock it was promised at its own price, with until when said
/// under it. The filled button is the plan this copy is most likely here for: the early price where it stands, else the
/// year. A sheet that offers the Pro week fills neither, since the week's own button is the one. Below them, in one
/// row, stand the terms and the privacy policy, which a subscription is sold beside, and the restore.
@MainActor
final class ProPlanButtons: UIStackView {
    /// A plan was pressed: the product, and the button to show working.
    var onBuy: ((StoreProduct, UIButton & WorkingButton) -> Void)?
    /// The store did not answer and the person asked again.
    var onRetry: (() -> Void)?

    private let leads: Bool
    private var yearlyButton: UIButton & WorkingButton = SecondaryButton(title: ProOffer.title)
    private var singleButton: UIButton & WorkingButton = SecondaryButton(title: ProOffer.title)
    private let yearlyCaption = ProPlanButtons.caption(ProPlans.yearlyCaption, color: Theme.Color.secondaryLabel)
    private let earlyCaption = ProPlanButtons.caption(nil, color: Theme.Color.accent)
    private let links = UIStackView()
    private var legal: [UIButton] = []
    private var plans = ProAccess.Plans()

    /// - Parameters:
    ///   - leads: whether a plan is the sheet's main action, which it is not while the week is offered.
    ///   - restore: the sheet's restore, made by `link`, which takes the last third of the row under the plans.
    init(leads: Bool, restore: UIButton) {
        self.leads = leads
        super.init(frame: .zero)
        axis = .vertical
        spacing = Theme.Spacing.s
        addLinks(restore)
        show(ProAccess.Plans(), isLoading: true)
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError() }

    /// Shows the plans the store answered with, or the way to ask again when it answered with none.
    func show(_ plans: ProAccess.Plans, isLoading: Bool = false) {
        self.plans = plans
        let early = plans.early != nil
        yearlyButton = Self.button(filled: leads && !early)
        singleButton = Self.button(filled: leads && early)
        yearlyButton.addTarget(self, action: #selector(yearlyTapped), for: .touchUpInside)
        singleButton.addTarget(self, action: #selector(singleTapped), for: .touchUpInside)
        yearlyButton.accessibilityIdentifier = "pro.plan.yearly"
        singleButton.accessibilityIdentifier = "pro.plan.single"
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        [yearlyButton, yearlyCaption, singleButton, earlyCaption, links].forEach(addArrangedSubview)
        setCustomSpacing(Theme.Spacing.xs, after: yearlyButton)
        setCustomSpacing(Theme.Spacing.xs, after: singleButton)

        if let yearly = plans.yearly {
            yearlyButton.setTitle(ProPlans.yearlyTitle(price: yearly.displayPrice))
        } else {
            yearlyButton.setTitle(isLoading ? ProOffer.title : ProPlans.unavailableTitle)
            yearlyButton.setLoading(isLoading)
        }
        yearlyButton.isHidden = plans.yearly == nil && !plans.isEmpty
        yearlyCaption.isHidden = plans.yearly == nil
        if let single = plans.early ?? plans.once {
            singleButton.setTitle(
                early ? ProPlans.earlyTitle(price: single.displayPrice) : ProPlans.onceTitle(price: single.displayPrice))
        }
        singleButton.isHidden = plans.early == nil && plans.once == nil
        earlyCaption.text = plans.earlyEnds.map(ProPlans.earlyCaption(until:))
        earlyCaption.isHidden = !early || plans.earlyEnds == nil
        legal.forEach { $0.isHidden = plans.isEmpty }
    }

    /// Holds every plan still while one of them is being bought.
    func setBusy(_ busy: Bool, on button: UIButton & WorkingButton) {
        button.setLoading(busy)
        for other in [yearlyButton, singleButton] where other !== button { other.isEnabled = !busy }
    }

    @objc private func yearlyTapped() {
        guard let yearly = plans.yearly else {
            onRetry?()
            return
        }
        onBuy?(yearly, yearlyButton)
    }

    @objc private func singleTapped() {
        guard let single = plans.early ?? plans.once else { return }
        onBuy?(single, singleButton)
    }

    /// A small text button of the row under the plans, free to take a second line in a language that needs one.
    static func link(_ title: String, color: UIColor) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.baseForegroundColor = color
        configuration.titleAlignment = .center
        configuration.titleLineBreakMode = .byWordWrapping
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: Theme.Spacing.xs, leading: 0, bottom: Theme.Spacing.xs, trailing: 0)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Theme.Ramp.font(.panelFootnote)
            return attributes
        }
        return UIButton(configuration: configuration)
    }

    private func addLinks(_ restore: UIButton) {
        links.axis = .horizontal
        links.spacing = Theme.Spacing.s
        links.alignment = .center
        links.distribution = .fillEqually
        legal = [(ProPlans.termsTitle, ProPlans.termsURL), (ProPlans.privacyTitle, ProPlans.privacyURL)].map { title, url in
            let button = Self.link(title, color: Theme.Color.secondaryLabel)
            button.addAction(UIAction { _ in UIApplication.shared.open(url) }, for: .touchUpInside)
            return button
        }
        (legal + [restore]).forEach(links.addArrangedSubview)
    }

    private static func button(filled: Bool) -> UIButton & WorkingButton {
        filled ? PrimaryButton(title: ProOffer.title) : SecondaryButton(title: ProOffer.title)
    }

    private static func caption(_ text: String?, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelFootnote)
        label.textColor = color
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }
}
