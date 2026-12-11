import AppKit
import TailscodeCore

/// The one card about Pro, in the sidebar's footer where the update card stands. While `ProNotice` has something to say
/// about money, a price that still stands or a charge that is coming, the card says that; otherwise it is the invitation,
/// drawn only while `ProInvitation` says it is due and gone for good on either button. A copy that can still start its
/// Pro week is handed the week by the card's own button; any other is told what Pro does and led to the Pro window.
@MainActor
final class ProInvitationCardView: NSView {
    var onUnlock: (() -> Void)?

    private let mark = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let body = NSTextField(wrappingLabelWithString: "")
    private let acceptButton = NSButton()
    private let notNowButton = NSButton()
    private let column = FillingStack()
    private var prices: [String: String] = [:]
    private var notice: ProNotice?
    private lazy var columnTrailing = column.trailingAnchor.constraint(
        equalTo: trailingAnchor, constant: -MacTheme.Spacing.m)

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.card
        layer?.borderWidth = 1

        mark.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        mark.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
        mark.contentTintColor = MacTheme.Color.accent
        title.lineBreakMode = .byTruncatingTail
        title.translatesAutoresizingMaskIntoConstraints = false
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        body.isSelectable = false
        body.translatesAutoresizingMaskIntoConstraints = false
        body.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let header = NSStackView(views: [mark, title, RowKit.spacer()])
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = MacTheme.Spacing.s

        notNowButton.title = ProInvitation.secondaryAction
        for (button, action) in [
            (acceptButton, #selector(accept)), (notNowButton, #selector(notNow)),
        ] {
            button.setButtonType(.momentaryPushIn)
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = MacTheme.Ramp.font(.control)
            button.target = self
            button.action = action
        }
        acceptButton.keyEquivalent = ""
        let buttons = NSStackView(views: [acceptButton, notNowButton, RowKit.spacer()])
        buttons.orientation = .horizontal
        buttons.alignment = .centerY
        buttons.spacing = MacTheme.Spacing.s

        column.spacing = MacTheme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        for row in [header, body, buttons] { column.addArrangedSubview(row) }
        addSubview(column)
        let inset = MacTheme.Spacing.m
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            columnTrailing,
            column.topAnchor.constraint(equalTo: topAnchor, constant: inset),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: ProInvitation.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: ProNotice.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: ProAccess.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(applyTheme), name: MacTheme.Chrome.didRepaint, object: nil)
        applyTheme()
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc func refresh() {
        let store = ProAccess.shared
        if store.isPro { ProInvitation.settle() }
        notice = store.notice(turns: ReviewPromptPolicy.successCount)
        let invitationDue = store.sellsPro && ProInvitation.isDue(isPro: store.hasProAccess)
        isHidden = notice == nil && !invitationDue
        sizeSidebarOnlyWhileShown()
        guard let notice else {
            let gift = ProInvitation.gift(canStartWeek: store.canStartProWeek)
            title.stringValue = ProInvitation.title(ProPersonalDetails.Facts(turns: ReviewPromptPolicy.successCount))
            body.stringValue = ProInvitation.body(gift)
            acceptButton.title = ProInvitation.primaryAction(gift)
            notNowButton.title = ProInvitation.secondaryAction
            return
        }
        let id = notice.pricedProductID
        title.stringValue = notice.title
        body.stringValue = notice.body(price: prices[id])
        acceptButton.title = notice.primaryAction
        notNowButton.title = notice.secondaryAction
        guard prices[id] == nil else { return }
        Task { @MainActor [weak self] in
            guard let price = await store.displayPrice(of: id), let self, self.prices[id] == nil else { return }
            self.prices[id] = price
            self.refresh()
        }
    }

    /// A hidden card lets go of its own width. Its buttons hug their titles, and through the footer's
    /// pins a French pair of them held the chat list 140 points wider than its floor on a Mac where the
    /// card was nowhere on screen.
    private func sizeSidebarOnlyWhileShown() {
        columnTrailing.isActive = !isHidden
    }

    @objc private func applyTheme() {
        layer?.backgroundColor = MacTheme.Color.canvasRaised.cgColor
        layer?.borderColor = MacTheme.Color.separator.cgColor
        title.font = MacTheme.Ramp.font(.cardTitle)
        title.textColor = MacTheme.Color.label
        body.font = MacTheme.Ramp.font(.panelFootnote)
        body.textColor = MacTheme.Color.secondaryLabel
        mark.contentTintColor = MacTheme.Color.accent
        for button in [acceptButton, notNowButton] { button.font = MacTheme.Ramp.font(.control) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyTheme()
    }

    /// A notice's button leads where it says: the Pro window for the early price, the store's page for the subscription
    /// when a charge is coming. The invitation's starts the Pro week of a copy that can still start one, on the person's
    /// press, and opens the Pro window for any other.
    @objc private func accept() {
        if let notice {
            ProNotice.dismiss(notice)
            switch notice {
            case .earlyOffer: onUnlock?()
            case .renewal, .owned: NSWorkspace.shared.open(ProPlans.manageURL)
            }
            return
        }
        let servers = ServerDirectory.shared.savedProfiles.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }.count
        if ProAccess.shared.startProWeek(servers: servers) {
            ProInvitation.settle()
            return
        }
        onUnlock?()
    }

    @objc private func notNow() {
        if let notice {
            ProNotice.dismiss(notice)
            return
        }
        ProInvitation.dismiss()
    }
}
