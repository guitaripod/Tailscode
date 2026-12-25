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
    /// A press on the words, for a notice that has more to say; it wears the mark that it does.
    var onOpen: (() -> Void)? { didSet { wearOpening() } }
    var onClose: (() -> Void)?

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let actionButton = SlopButton(type: .system)
    private let closeButton = SlopButton(type: .system)
    private let words = UIStackView()
    private let row = UIStackView()
    private let more = UIImageView(image: UIImage(systemName: "info.circle"))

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

    /// Changes the line under the title, for a notice that stands and has news.
    func say(_ detail: String) {
        guard detailLabel.text != detail else { return }
        detailLabel.text = detail
        if onOpen != nil { words.accessibilityLabel = "\(titleLabel.text ?? ""), \(detail)" }
    }

    private func wearOpening() {
        guard onOpen != nil, more.superview == nil else { return }
        more.tintColor = Theme.Color.secondaryLabel
        more.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        more.setContentHuggingPriority(.required, for: .horizontal)
        more.setContentCompressionResistancePriority(.required, for: .horizontal)
        row.insertArrangedSubview(more, at: 0)
        words.isAccessibilityElement = true
        words.accessibilityTraits = .button
        words.accessibilityLabel = "\(titleLabel.text ?? ""), \(detailLabel.text ?? "")"
        words.accessibilityHint = FeatureGuide.title
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(opened)))
    }

    @objc private func opened() { onOpen?() }

    override func accessibilityActivate() -> Bool {
        guard let onOpen else { return false }
        onOpen()
        return true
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
        if viewModel.contextID == DeviceChat.profileID, deviceNotice == nil {
            deviceNotice = seatDeviceNotice()
            composer.asksDevice = true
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
            ServerAddition.request(from: self) { [weak self] in
                self?.presentSetup { [weak self] in
                    _ = self?.navigationController?.popToRootViewController(animated: true)
                }
            }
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

    /// What the model inside the device cannot do, over every chat with it for good: there is no way
    /// to put it away. A press opens its page of the guide, and the button takes the chat to an agent.
    private func seatDeviceNotice() -> ChatNoticeBar {
        let notice = ChatNoticeBar(
            title: DeviceChatWords.headline, detail: DeviceChatWords.standing(used: transcriptFill?.used),
            action: DeviceChatWords.toAgent)
        notice.onAction = { [weak self] in self?.continueWithAgent() }
        notice.onOpen = { [weak self] in self?.explainDeviceChat() }
        seat(notice)
        return notice
    }

    /// Says how much of the model's memory the chat has used now, or that the model went away.
    func refreshDeviceNotice() {
        deviceNotice?.say(DeviceChatWords.standing(used: transcriptFill?.used))
    }

    private func explainDeviceChat() {
        FeatureGuideViewController.present(
            .deviceChat, standing: DeviceChatWords.standing(used: transcriptFill?.used),
            offer: FeatureGuideViewController.Offer(
                title: DeviceChatWords.continueWithAgent, symbol: "arrow.turn.up.right",
                action: { [weak self] in self?.continueWithAgent() }),
            from: self)
    }

    /// The chooser on the machines that have agents, whose pick takes this conversation along to one that
    /// can do the work. With no server yet there is nobody to hand it to, and connecting one comes first.
    private func continueWithAgent() {
        MidgarLog.info("device chat: to an agent, \(viewModel.state.messages.count) messages", category: .chat)
        guard !ConnectionController.shared.profiles.isEmpty else {
            return ServerAddition.request(from: self) { [weak self] in
                self?.presentSetup { [weak self] in self?.pickAnAgent() }
            }
        }
        pickAnAgent()
    }

    private func pickAnAgent() {
        presentModelPicker()
        modelPicker?.showAgents()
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

    /// The way out of a chat that has no server behind it: the same first-run checklist the welcome
    /// screen shows, over the conversation, with the Close that a sheet needs. What follows a machine
    /// connected here is the chat's: the demo leaves for Home, rather than keeping the person in a
    /// conversation that was never theirs, and a chat with the device's model goes on to its agents.
    private func presentSetup(then land: @escaping () -> Void) {
        Theme.Haptics.tap()
        MidgarLog.info("setup opened from a chat with no server", category: .lifecycle)
        let setup = ServerSetupViewController(mode: .firstRun)
        setup.entry = .command
        let nav = UINavigationController(rootViewController: setup)
        nav.modalPresentationStyle = .pageSheet
        nav.navigationBar.prefersLargeTitles = true
        setup.navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { [weak nav] _ in nav?.dismiss(animated: true) })
        setup.onConnected = { [weak nav] in
            MidgarLog.info("setup from a chat with no server finished", category: .lifecycle)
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
