import MidgarCore
import TailscodeCore
import UIKit

/// A slim standing notice over the composer: one true thing about this conversation, the action
/// that answers it, and — when the note is only news — a way to put it away. It is drawn on the
/// chat's own surface rather than on glass, because it lives inside the composer's stack and must
/// not read as a control floating over the conversation.
@MainActor
final class ChatNoticeBar: UIView {
    var onAction: (() -> Void)?
    var onClose: (() -> Void)?

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let actionButton = SlopButton(type: .system)
    private let closeButton = SlopButton(type: .system)
    private let words = UIStackView()
    private let row = UIStackView()

    init(title: String, detail: String, action: String, showsClose: Bool = false) {
        super.init(frame: .zero)
        titleLabel.text = title
        detailLabel.text = detail
        configureButtons(action)
        build(showsClose: showsClose)
        applyFonts()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (bar: ChatNoticeBar, _) in bar.applyFonts()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static var inset: CGFloat { CGFloat(ChatChrome.chip(on: .touch).padding) }

    private func build(showsClose: Bool) {
        backgroundColor = ChatChip.fillColor(share: ChatChrome.fill(.live).inkShare)
        layer.cornerRadius = CGFloat(ChatChrome.Radius.card)
        layer.cornerCurve = .continuous

        titleLabel.textColor = Theme.Color.label
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.numberOfLines = 2
        titleLabel.accessibilityTraits = .header

        detailLabel.textColor = Theme.Color.secondaryLabel
        detailLabel.adjustsFontForContentSizeCategory = true
        detailLabel.numberOfLines = 2
        detailLabel.lineBreakMode = .byTruncatingTail

        words.axis = .vertical
        words.alignment = .fill
        words.spacing = 2
        words.addArrangedSubview(titleLabel)
        words.addArrangedSubview(detailLabel)
        words.setContentHuggingPriority(.defaultLow, for: .horizontal)
        words.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addArrangedSubview(words)
        row.addArrangedSubview(actionButton)
        if showsClose { row.addArrangedSubview(closeButton) }
        addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.s),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.s),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
        ])

        accessibilityContainerType = .semanticGroup
    }

    private func configureButtons(_ title: String) {
        var action = UIButton.Configuration.plain()
        action.title = title
        action.baseForegroundColor = Theme.Color.accent
        action.contentInsets = .zero
        actionButton.configuration = action
        actionButton.setContentHuggingPriority(.required, for: .horizontal)
        actionButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        actionButton.addAction(
            UIAction { [weak self] _ in self?.onAction?() }, for: .touchUpInside)

        var close = UIButton.Configuration.plain()
        close.image = UIImage(
            systemName: "xmark",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        close.baseForegroundColor = Theme.Color.secondaryLabel
        close.contentInsets = .zero
        closeButton.configuration = close
        closeButton.accessibilityLabel = String(localized: "Dismiss")
        closeButton.setContentHuggingPriority(.required, for: .horizontal)
        closeButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        closeButton.addAction(
            UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
    }

    /// The ramp asks for a role, not a weight, and this title is the one label in the chat's chrome
    /// that must read as a name rather than as a fact — so the ramp's size is kept and the face is
    /// asked for in medium, rebuilt whenever the person changes their text size.
    private func applyFonts() {
        titleLabel.font = UIFont.systemFont(
            ofSize: Theme.Ramp.font(.panelLabel).pointSize, weight: .medium)
        detailLabel.font = Theme.Ramp.font(.panelDetail)
        guard var action = actionButton.configuration else { return }
        action.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            incoming in
            var outgoing = incoming
            outgoing.font = Theme.Ramp.font(.control)
            return outgoing
        }
        actionButton.configuration = action
    }
}

extension ChatViewController {
    /// The slim notes that stand between the transcript and the box. The demo says once, in the one
    /// conversation that can never reach a machine, that none of it is real; the free tier's second
    /// Live Activity says so where the person pressed Send, because the turn they sent runs anyway
    /// and nothing else on screen would tell them a card was refused.
    func updateNotices() {
        guard isViewLoaded else { return }
        if viewModel.contextID.hasPrefix(DemoWorld.profilePrefix), demoNotice == nil,
            !demoNoticeDismissed
        {
            demoNotice = seatDemoNotice()
        }
        if viewModel.showsActivityLimit {
            if activityNotice == nil { activityNotice = seatActivityNotice() }
        } else if let notice = activityNotice {
            activityNotice = nil
            unseat(notice)
        }
        noticeStack.isHidden = noticeStack.arrangedSubviews.isEmpty
    }

    private func seatDemoNotice() -> ChatNoticeBar {
        let notice = ChatNoticeBar(
            title: String(localized: "This is the demo."),
            detail: String(localized: "Nothing here is real."),
            action: String(localized: "Set up a machine"), showsClose: true)
        notice.onAction = { [weak self] in
            guard let self else { return }
            ServerAddition.request(from: self) { [weak self] in self?.presentDemoSetup() }
        }
        notice.onClose = { [weak self] in
            guard let self, let notice = self.demoNotice else { return }
            Theme.Haptics.selection()
            self.demoNoticeDismissed = true
            self.demoNotice = nil
            self.unseat(notice)
        }
        seat(notice)
        return notice
    }

    private func seatActivityNotice() -> ChatNoticeBar {
        let notice = ChatNoticeBar(
            title: ProActivityNote.title, detail: ProActivityNote.detail,
            action: ProActivityNote.action, showsClose: true)
        notice.onAction = { [weak self] in self?.presentActivityUpgrade() }
        notice.onClose = { [weak self] in
            Theme.Haptics.selection()
            self?.viewModel.clearActivityLimit()
        }
        seat(notice)
        return notice
    }

    private func seat(_ notice: ChatNoticeBar) {
        noticeStack.isHidden = false
        guard !UIAccessibility.isReduceMotionEnabled else {
            notice.alpha = 1
            noticeStack.addArrangedSubview(notice)
            updateTranscriptInsets()
            return
        }
        notice.alpha = 0
        noticeStack.addArrangedSubview(notice)
        UIView.animate(withDuration: 0.2) { notice.alpha = 1 }
        updateTranscriptInsets()
    }

    private func unseat(_ notice: ChatNoticeBar) {
        guard !UIAccessibility.isReduceMotionEnabled else {
            notice.removeFromSuperview()
            noticeStack.isHidden = noticeStack.arrangedSubviews.isEmpty
            updateTranscriptInsets()
            return
        }
        UIView.animate(withDuration: 0.2) {
            notice.alpha = 0
        } completion: { [weak self] _ in
            notice.removeFromSuperview()
            guard let self else { return }
            self.noticeStack.isHidden = self.noticeStack.arrangedSubviews.isEmpty
            self.updateTranscriptInsets()
        }
    }

    /// The demo's way out: the same first-run checklist the welcome screen shows, over the
    /// conversation, with the Close that a sheet needs. A machine connected here replaces the
    /// demo's Home rather than leaving the person in a conversation that was never theirs.
    private func presentDemoSetup() {
        Theme.Haptics.tap()
        MidgarLog.info("demo handoff: setup opened from the chat", category: .lifecycle)
        let setup = ServerSetupViewController(mode: .firstRun)
        setup.entry = .question
        let nav = UINavigationController(rootViewController: setup)
        nav.modalPresentationStyle = .pageSheet
        nav.navigationBar.prefersLargeTitles = true
        setup.navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak nav] _ in nav?.dismiss(animated: true) })
        setup.onConnected = { [weak self, weak nav] in
            guard let self else { return }
            MidgarLog.info("demo handoff: setup finished", category: .lifecycle)
            let land: () -> Void = {
                _ = self.navigationController?.popToRootViewController(animated: true)
            }
            guard let nav, nav.presentingViewController != nil else {
                land()
                return
            }
            nav.dismiss(animated: true, completion: land)
        }
        present(nav, animated: true)
    }

    private func presentActivityUpgrade() {
        guard let notice = activityNotice else { return }
        Theme.Haptics.tap()
        ProUpgradeViewController.present(
            from: self, lead: .activities, placement: .feature, source: notice,
            onAccess: { [weak self] in self?.viewModel.clearActivityLimit() })
    }

    /// Pro bought, started as a week, or restored anywhere in the app answers the note without a
    /// second press: the limit it spoke about is gone.
    @objc func proAccessChanged() {
        guard ProAccess.shared.hasProAccess else { return }
        viewModel.clearActivityLimit()
    }
}
