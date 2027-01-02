import MidgarCore
import TailscodeCore
import UIKit

/// The one question a newcomer is asked about how the app looks once there are chats to look at:
/// which of the chat list's looks is theirs. It comes as the first machine connects, a press on a
/// look puts it on, and Continue leaves with whichever is on.
@MainActor
final class ChatLookStepViewController: UIViewController {
    var onFinished: (() -> Void)?

    private let scroll = UIScrollView()
    private let column = UIStackView()
    private let picker = ChatLookPicker()
    private let explanation = UILabel()
    private let footer = OnboardingFooterBar()
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.hidesBackButton = true
        navigationItem.largeTitleDisplayMode = .never
        build()
        show(ChatListSettingsStore.current.preset)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ChatLookOffer.noteAsked()
        MidgarLog.info("chat look step shown", category: .lifecycle)
    }

    private func build() {
        let headline = UILabel()
        headline.text = ChatListSettingsWords.offerTitle
        headline.font = Theme.Font.display(.title2)
        headline.textColor = Theme.Color.label
        headline.accessibilityTraits = .header
        let detail = UILabel()
        detail.text = ChatListSettingsWords.offerDetail
        detail.font = Theme.Ramp.font(.panelLabel)
        detail.textColor = Theme.Color.secondaryLabel
        explanation.font = Theme.Ramp.font(.panelLabel)
        explanation.textColor = Theme.Color.secondaryLabel
        for label in [headline, detail, explanation] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }

        picker.onPick = { [weak self] preset in
            ChatListSettingsStore.update { $0.preset = preset }
            self?.show(preset)
        }
        column.axis = .vertical
        column.spacing = Theme.Spacing.l
        [headline, detail, picker, explanation].forEach(column.addArrangedSubview)
        column.setCustomSpacing(Theme.Spacing.s, after: headline)
        column.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(column)
        view.addSubview(scroll)
        view.addSubview(footer)

        footer.primary.setTitle(ChatListSettingsWords.offerConfirm)
        footer.primary.addAction(UIAction { [weak self] _ in self?.finish() }, for: .primaryActionTriggered)

        let width = column.widthAnchor.constraint(
            equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Theme.Spacing.l)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            column.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.s),
            column.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.l),
            column.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            width.withPriority(UILayoutPriority(999)),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: 920),
            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fillThePage()
        let covered = max(0, footer.bounds.height - view.safeAreaInsets.bottom)
        guard scroll.contentInset.bottom != covered else { return }
        scroll.contentInset.bottom = covered
        scroll.verticalScrollIndicatorInsets.bottom = covered
    }

    /// On an iPad the four lists take the room a phone does not have, half the page at most.
    private func fillThePage() {
        picker.stand(picker.isOneRow ? view.bounds.height * 0.42 : 0)
    }

    private func show(_ preset: ChatRowPreset) {
        picker.show(preset)
        explanation.text = preset.explanation
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        Theme.Haptics.success()
        MidgarLog.info("chat look chosen: \(ChatListSettingsStore.current.preset.rawValue)", category: .lifecycle)
        onFinished?()
    }
}
