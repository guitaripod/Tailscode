import CodingAgentKit
import TailscodeCore
import UIKit

/// Home's one line while anything is scheduled: what asks next, when and where. Its identity is
/// nothing; what it says arrives through reconfigure.
struct ScheduleLineCard: Hashable {
    let line: String

    static func == (lhs: ScheduleLineCard, rhs: ScheduleLineCard) -> Bool { true }
    func hash(into hasher: inout Hasher) {}
}

/// The one thing Home says about a machine without being asked (`MachineNews`): a move to one
/// server, a move just made, or agents nobody has been told about. Its identity is nothing; what
/// it says arrives through reconfigure.
struct MachineNewsCard: Hashable {
    let news: MachineNews

    static func == (lhs: MachineNewsCard, rhs: MachineNewsCard) -> Bool { true }
    func hash(into hasher: inout Hasher) {}

    /// Everything the cell draws, so a change to any of it redraws the card.
    func sign(into hasher: inout Hasher) {
        hasher.combine(news.title)
        hasher.combine(news.detail)
        hasher.combine(news.command)
        hasher.combine(news.primary)
        hasher.combine(news.secondary)
        hasher.combine(news.isBusy)
        hasher.combine(news.symbol)
    }
}

final class ScheduleLineCell: UICollectionViewCell {
    private let icon = UIImageView()
    private let label = UILabel()
    private let chevron = UIImageView()
    private let capsule = CapsuleView()

    override var isHighlighted: Bool {
        didSet { contentView.alpha = isHighlighted ? 0.6 : 1 }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        capsule.backgroundColor = Theme.Color.groupedSurface
        capsule.layer.cornerCurve = .continuous
        capsule.translatesAutoresizingMaskIntoConstraints = false
        capsule.isUserInteractionEnabled = false
        icon.image = UIImage(
            systemName: "clock", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        icon.tintColor = Theme.Color.accent
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.font = Theme.Ramp.font(.statusLine)
        label.textColor = Theme.Color.label
        label.numberOfLines = 2
        label.lineBreakMode = .byTruncatingTail
        label.adjustsFontForContentSizeCategory = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chevron.image = UIImage(
            systemName: "chevron.right",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [icon, label, chevron])
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Theme.Spacing.s, leading: Theme.Spacing.m, bottom: Theme.Spacing.s, trailing: Theme.Spacing.m)
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(capsule)
        contentView.addSubview(row)
        NSLayoutConstraint.activate([
            capsule.topAnchor.constraint(equalTo: contentView.topAnchor),
            capsule.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            capsule.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            capsule.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            row.topAnchor.constraint(equalTo: contentView.topAnchor),
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: 40),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = Localized.text("Opens everything scheduled")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ card: ScheduleLineCard) {
        label.text = card.line
        accessibilityLabel = card.line
    }
}

final class MachineNewsCell: ContentCardCell {
    var onPrimary: (() -> Void)?
    var onSecondary: (() -> Void)?
    var onShare: ((String, UIView) -> Void)?

    private let icon = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let titleLabel = UILabel()
    private let bodyLabel = UILabel()
    private let commandSlot = UIStackView()
    private let primaryButton = PrimaryButton(title: "")
    private let secondaryButton = UIButton(type: .system)
    private let buttons = UIStackView()
    private var shownCommand: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        icon.tintColor = Theme.Color.accent
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        spinner.color = Theme.Color.accent
        spinner.hidesWhenStopped = true
        spinner.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        titleLabel.textColor = Theme.Color.label
        titleLabel.numberOfLines = 0
        titleLabel.adjustsFontForContentSizeCategory = true
        bodyLabel.font = Theme.Ramp.font(.panelFootnote)
        bodyLabel.textColor = Theme.Color.secondaryLabel
        bodyLabel.adjustsFontForContentSizeCategory = true
        commandSlot.axis = .vertical
        var later = UIButton.Configuration.gray()
        later.baseForegroundColor = Theme.Color.secondaryLabel
        later.cornerStyle = .large
        later.buttonSize = .large
        secondaryButton.configuration = later
        primaryButton.addAction(UIAction { [weak self] _ in self?.onPrimary?() }, for: .touchUpInside)
        secondaryButton.addAction(UIAction { [weak self] _ in self?.onSecondary?() }, for: .touchUpInside)
        let header = UIStackView(arrangedSubviews: [icon, spinner, titleLabel])
        header.alignment = .center
        header.spacing = Theme.Spacing.s
        buttons.addArrangedSubview(primaryButton)
        buttons.addArrangedSubview(secondaryButton)
        buttons.spacing = Theme.Spacing.s
        buttons.distribution = .fillEqually
        let column = UIStackView(arrangedSubviews: [header, bodyLabel, commandSlot, buttons])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            column.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m),
        ])
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ card: MachineNewsCard) {
        let news = card.news
        icon.image = UIImage(
            systemName: news.symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        icon.tintColor = Self.tint(of: news)
        icon.isHidden = news.isBusy
        if news.isBusy { spinner.startAnimating() } else { spinner.stopAnimating() }
        titleLabel.text = news.title
        bodyLabel.text = news.detail
        bodyLabel.numberOfLines = news.isBusy ? 2 : 0
        bodyLabel.lineBreakMode = news.isBusy ? .byTruncatingMiddle : .byWordWrapping
        show(command: news.command)
        primaryButton.configuration?.title = news.primary
        primaryButton.isHidden = news.primary == nil
        secondaryButton.configuration?.title = news.secondary
        secondaryButton.isHidden = news.secondary == nil
        buttons.isHidden = news.primary == nil && news.secondary == nil
        accessibilityElements =
            [titleLabel, bodyLabel] + commandSlot.arrangedSubviews
            + [primaryButton, secondaryButton].filter { !$0.isHidden }
    }

    private static func tint(of news: MachineNews) -> UIColor {
        if case .moved = news.subject { return Theme.Color.success }
        return Theme.Color.accent
    }

    /// The line to run on the machine, drawn to be copied or handed to another device. Built
    /// again only when the line itself changes, so its copied mark survives a redraw.
    private func show(command: String?) {
        guard command != shownCommand else { return }
        shownCommand = command
        commandSlot.arrangedSubviews.forEach { $0.removeFromSuperview() }
        commandSlot.isHidden = command == nil
        guard let command else { return }
        let block = CommandBlockView(command: command)
        block.onShare = { [weak self] text, source in self?.onShare?(text, source) }
        commandSlot.addArrangedSubview(block)
    }
}

extension HomeViewController {
    /// Everything scheduled, beside the list on an iPad and pushed on a phone.
    func pushSchedules() {
        Theme.Haptics.tap()
        if let workspace {
            return workspace.show(place: SchedulesViewController())
        }
        navigationController?.pushViewController(SchedulesViewController(), animated: true)
    }

    @objc func machineDeskChanged() {
        applySnapshot()
    }

    var scheduleLine: ScheduleLineCard? {
        MachineDesk.shared.board.homeLine().map(ScheduleLineCard.init(line:))
    }

    /// Whether the machine the box is aimed at can be asked later, which the model inside the device cannot.
    var asksLater: Bool { composerAim?.profile.isServer != false }

    /// Holding Send: ask this later on the aimed machine, or sharpen it first where the device can.
    /// The deck is always offered, even when enhancement cannot run: it is the deck that says why.
    func presentSendHold(text: String, from view: UIView) {
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if asksLater {
            sheet.addAction(
                UIAlertAction(title: ScheduleWords.askLaterMenu, style: .default) { [weak self] _ in
                    self?.askLater(text: text)
                })
        }
        sheet.addAction(
            UIAlertAction(title: Localized.text("Enhance prompt"), style: .default) { [weak self] _ in
                self?.enhanceFromHold(text)
            })
        sheet.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = view.bounds
        present(sheet, animated: true)
    }

    func askLater(text: String) {
        guard let aim = composerAim, let backend = viewModel.backend(forProfileID: aim.profile.id) else { return }
        let choice = modelChoices[aim.memoryKey]
        Theme.Haptics.tap()
        AskLaterViewController.present(
            from: self,
            context: AskLaterViewController.Context(
                profile: aim.profile, backend: backend, text: text, selection: choice?.model,
                effort: choice?.effort, directory: aim.directory, sessionID: nil))
    }

    var machineNews: MachineNewsCard? {
        MachineDesk.shared.newsCard.map(MachineNewsCard.init(news:))
    }

    /// A chat that is open while its server moves to the machine's one server would go on
    /// talking to the server it was opened on. It is opened again from where it is now, under
    /// the id it goes by there.
    func reopen(after move: ChatRehoming) {
        guard let stack = navigationController,
            let chat = stack.viewControllers.compactMap({ $0 as? ChatViewController }).last,
            chat.viewModel.contextID == move.from
        else { return }
        let id = move.session(chat.sessionID)
        stack.popToRootViewController(animated: false)
        pendingDeepLink = (id, Date())
        Task { await load(.user) }
    }

    /// Hands a command to anything that takes text: AirDrop, Messages, a note.
    func shareCommand(_ text: String, from source: UIView) {
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = source
        sheet.popoverPresentationController?.sourceRect = source.bounds
        present(sheet, animated: true)
    }
}

#if DEBUG
    extension HomeViewController {
        /// Puts Scheduled, a schedule's page, or the demo machine's agents on screen at launch, so
        /// each can be photographed without a hand.
        func openMachineScreensForVerification() {
            let environment = ProcessInfo.processInfo.environment
            let agents =
                environment["TAILSCODE_OPEN_MACHINE_AGENTS"] != nil || environment["TAILSCODE_OPEN_AGENT"] != nil
                || environment["TAILSCODE_OPEN_MORE_AGENTS"] != nil
            let scheduleID = environment["TAILSCODE_OPEN_SCHEDULE"]
            guard agents || scheduleID != nil || environment["TAILSCODE_OPEN_SCHEDULED"] != nil else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self else { return }
                if agents {
                    let profile =
                        ConnectionController.shared.profiles.first { $0.id == DemoWorld.claudeProfile.id }
                        ?? ConnectionController.shared.profiles.first { $0.backend == .claudeCode }
                    guard let profile else { return }
                    self.navigationController?.pushViewController(
                        ServerDetailViewController(profile: profile), animated: false)
                    return
                }
                MachineDesk.shared.refresh(force: true)
                for _ in 0..<40 where MachineDesk.shared.board.isEmpty {
                    try? await Task.sleep(for: .seconds(0.25))
                }
                if let scheduleID,
                    let row = MachineDesk.shared.board.rows.first(where: { $0.schedule.id == scheduleID })
                {
                    if let workspace = self.workspace {
                        workspace.show(place: ScheduleDetailViewController(row: row), animated: false)
                    } else {
                        self.navigationController?.pushViewController(
                            ScheduleDetailViewController(row: row), animated: false)
                    }
                    return
                }
                self.pushSchedules()
            }
        }
    }
#endif
