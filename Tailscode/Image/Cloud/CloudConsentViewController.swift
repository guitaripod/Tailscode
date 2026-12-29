import TailscodeCore
import UIKit

/// What leaves the network with a cloud picture, asked once before the first one does. The words are Core's and
/// belong to a version of the agreement; closing the sheet in any other way than agreeing sends nothing.
@MainActor
final class CloudConsentViewController: CloudPageViewController {
    private let agreed: @MainActor () -> Void
    private lazy var agree = PrimaryButton(title: CloudWords.agree)
    private lazy var trouble = label(nil, .panelFootnote, Theme.Color.danger)

    private init(agreed: @escaping @MainActor () -> Void) {
        self.agreed = agreed
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// - Parameter agreed: what goes on once the sheet has gone.
    static func present(over presenter: UIViewController, agreed: @escaping @MainActor () -> Void) {
        CloudConsentViewController(agreed: agreed).rise(over: presenter)
    }

    override func fill() {
        let title = headline(CloudWords.consentTitle)
        column.addArrangedSubview(title)
        let body = label(CloudWords.consentBody, .panelDetail, Theme.Color.secondaryLabel)
        column.addArrangedSubview(body)
        column.setCustomSpacing(Theme.Spacing.xs, after: title)
        column.setCustomSpacing(20, after: body)
        let facts = CloudWords.consentFacts.map(row)
        facts.forEach(column.addArrangedSubview)
        facts.dropLast().forEach { column.setCustomSpacing(Theme.Spacing.l, after: $0) }
        column.addArrangedSubview(links())

        trouble.textAlignment = .center
        trouble.isHidden = true
        agree.addAction(UIAction { [weak self] _ in self?.agreePressed() }, for: .touchUpInside)
        agree.accessibilityIdentifier = "cloud.agree"
        [trouble, agree, quiet(CloudWords.notNow) { [weak self] in self?.dismiss(animated: true) }]
            .forEach(foot.addArrangedSubview)
    }

    private func row(_ fact: CloudWords.Fact) -> UIView {
        let title = label(fact.title, .rowTitleStrong)
        let detail = label(fact.detail, .panelDetail, Theme.Color.secondaryLabel)
        let words = UIStackView(arrangedSubviews: [title, detail])
        words.axis = .vertical
        words.spacing = 1
        let row = UIStackView(arrangedSubviews: [mark(fact.symbol), words])
        row.spacing = Theme.Spacing.m
        row.alignment = .top
        row.isAccessibilityElement = true
        row.accessibilityLabel = "\(fact.title), \(fact.detail)"
        return row
    }

    private func agreePressed() {
        Theme.Haptics.tap()
        agree.setLoading(true)
        trouble.isHidden = true
        isModalInPresentation = true
        Task { [weak self] in
            do {
                try await CloudDesk.shared.agree()
                guard let self else { return }
                Theme.Haptics.success()
                let agreed = self.agreed
                self.dismiss(animated: true) { agreed() }
            } catch {
                guard let self else { return }
                Theme.Haptics.warning()
                self.agree.setLoading(false)
                self.isModalInPresentation = false
                self.trouble.text = (error as? CloudRefusal ?? CloudRefusal(.silent)).title
                self.trouble.isHidden = false
                UIAccessibility.post(notification: .announcement, argument: self.trouble.text)
            }
        }
    }
}

extension UIButton {
    /// The same button, opening a page of the web.
    func opening(_ url: URL) -> Self {
        addAction(UIAction { _ in UIApplication.shared.open(url) }, for: .touchUpInside)
        accessibilityTraits = .link
        return self
    }
}
