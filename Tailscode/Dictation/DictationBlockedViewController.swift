import TailscodeCore
import UIKit

/// Why the microphone cannot be heard, and the one thing to do about it.
@MainActor
final class DictationBlockedViewController: UIViewController {
    private let problem: DictationProblem

    init(problem: DictationProblem) {
        self.problem = problem
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        if let sheet = sheetPresentationController {
            sheet.detents = [.custom { _ in 360 }]
            sheet.prefersGrabberVisible = true
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedSurface
        let icon = UIImageView(
            image: UIImage(
                systemName: "mic.slash",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)))
        icon.tintColor = Theme.Color.warning
        icon.contentMode = .center
        icon.backgroundColor = Theme.Color.warning.withAlphaComponent(0.16)
        icon.layer.cornerRadius = 28
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 56).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let title = UILabel()
        title.text = DictationReading.blockedTitle(problem)
        title.font = Theme.Font.display(.title3, weight: .bold)
        title.adjustsFontForContentSizeCategory = true
        title.textAlignment = .center
        title.numberOfLines = 0

        let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        let body = UILabel()
        body.text = DictationReading.blockedBody(problem, device: device)
        body.font = .preferredFont(forTextStyle: .body)
        body.adjustsFontForContentSizeCategory = true
        body.textColor = Theme.Color.secondaryLabel
        body.textAlignment = .center
        body.numberOfLines = 0

        var primary = Theme.Glass.buttonConfiguration(prominent: true)
        primary.cornerStyle = .capsule
        primary.title = problem == .microphoneDenied ? DictationReading.openSettings : DictationReading.tryAgain
        let action = UIButton(configuration: primary)
        action.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                if self.problem == .microphoneDenied, let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
                DictationEngines.shared.moved()
                self.dismiss(animated: true)
            }, for: .primaryActionTriggered)
        action.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true

        var secondary = UIButton.Configuration.plain()
        secondary.title = DictationReading.notNow
        let later = UIButton(configuration: secondary)
        later.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .primaryActionTriggered)

        let fine = UILabel()
        fine.text = DictationReading.privacy(device: device)
        fine.font = .preferredFont(forTextStyle: .footnote)
        fine.adjustsFontForContentSizeCategory = true
        fine.textColor = Theme.Color.tertiaryLabel
        fine.textAlignment = .center
        fine.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [icon, title, body, action, later, fine])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.setCustomSpacing(16, after: body)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 32),
            action.leadingAnchor.constraint(equalTo: stack.leadingAnchor),
            action.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
    }
}
