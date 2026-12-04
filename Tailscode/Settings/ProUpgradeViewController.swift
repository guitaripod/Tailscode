import MidgarCommerce
import MidgarCore
import MidgarStage
import TailscodeCore
import UIKit

/// The Pro sheet. Shown only when a gate is touched or the Settings row is tapped — never on launch, never on a timer.
/// It leads with the person (`ProPersonalDetails`) and lists what they get; nothing on it asks for anything. A copy that
/// never had a Pro week is offered one here, as the primary action, with the purchase beside it; whichever the person
/// takes, the thing that brought them here carries on. Its top is the stage every Midgar app shares, dressed by
/// `ProStage`: it swells when the person reaches for the purchase or a restore and celebrates when Pro arrives, and the
/// sheet lets that be watched before it closes itself.
@MainActor
final class ProUpgradeViewController: UIViewController, UIScrollViewDelegate {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let offersWeek = ProAccess.shared.canStartProWeek
    private lazy var purchaseButton: UIButton & WorkingButton =
        offersWeek
        ? SecondaryButton(title: String(localized: "Unlock Pro")) : PrimaryButton(title: String(localized: "Unlock Pro"))
    private let weekButton = PrimaryButton(title: ProWeek.startTitle)
    private let restoreButton = UIButton(type: .system)
    private let statusLabel = UILabel()
    private let priceNoteLabel = UILabel()
    private var proProduct: StoreProduct?
    private let lead: Lead
    private let facts = ProPersonalDetails.Facts.onThisDevice
    private let placement: MidgarSignal.Placement
    private var hasReportedShown = false
    private let onAccess: (() -> Void)?
    /// Set once what brought the person here has been carried on, so a purchase and the store's own news of it never
    /// run it twice.
    private var hasCarriedOn = false
    private lazy var hero = ProHero(heroSubject, inks: ProStage.Inks(traitCollection))
    /// What still has to run once the sheet has gone, from Pro arriving until it has.
    private var owed: (() -> Void)?
    private var farewell: Task<Void, Never>?
    /// Whether Pro was held when the store last had news, so only its arrival is celebrated.
    private var heldPro = ProAccess.shared.isPro

    /// Which perk brought somebody here, so the sheet leads with the thing they touched rather than
    /// the general case.
    enum Lead {
        case general
        case delegate
        case steer
        /// A second running session was refused its Live Activity on the free tier, so the sheet leads with what
        /// Pro keeps on the Lock Screen.
        case activities
        /// An approval or an answer that needs Pro, with what the agent is waiting on, shown whole; a command is set in
        /// the code face, a question in the reading one.
        case decision(String, isCommand: Bool)

        /// Whether a press that needs Pro brought the sheet up, so it opens tall enough to show the way to Pro.
        var asksForAction: Bool {
            switch self {
            case .general, .delegate: false
            case .steer, .activities, .decision: true
            }
        }

        /// Whether the second running turn is why the sheet is here, so the card it could not keep leads the perks.
        var leadsWithActivities: Bool {
            if case .activities = self { return true }
            return false
        }
    }

    /// - Parameters:
    ///   - placement: Where the sheet was opened from, sent with `paywall.view`.
    ///   - onAccess: What to carry on with once Pro is open, by the week, a purchase or a restore, run after the sheet
    ///     has gone.
    init(lead: Lead = .general, placement: MidgarSignal.Placement, onAccess: (() -> Void)? = nil) {
        self.lead = lead
        self.placement = placement
        self.onAccess = onAccess
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// - Parameter source: the control that was pressed; the sheet grows out of it and goes back into it.
    static func present(
        from presenter: UIViewController, lead: Lead = .general, placement: MidgarSignal.Placement,
        source: UIView? = nil, onAccess: (() -> Void)? = nil
    ) {
        let nav = UINavigationController(
            rootViewController: ProUpgradeViewController(lead: lead, placement: placement, onAccess: onAccess))
        if let source, source.window != nil, !UIAccessibility.isReduceMotionEnabled {
            nav.preferredTransition = .zoom { [weak source] _ in source?.window == nil ? nil : source }
        }
        if let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            if ProAccess.shared.canStartProWeek || lead.asksForAction { sheet.selectedDetentIdentifier = .large }
        }
        presenter.present(nav, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Tailscode Pro"
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .close, target: self, action: #selector(close))
        build()
        NotificationCenter.default.addObserver(
            self, selector: #selector(proStateChanged), name: ProAccess.didChange, object: nil)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (sheet: ProUpgradeViewController, _) in sheet.dressHero()
        }
        Task { await load() }
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        dressHero()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("paywall")
        reportShownOnce()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard navigationController?.isBeingDismissed == true || isBeingDismissed else { return }
        noteDeclinedGateIfNeeded()
        farewell?.cancel()
        payOwed()
    }

    /// A sheet that a limit or a feature opened, closed without Pro, holds the review ask for this run
    /// (`ReviewPromptPolicy`); one opened from Settings, Home or onboarding declines nothing.
    private func noteDeclinedGateIfNeeded() {
        guard placement == .limit || placement == .feature, !ProAccess.shared.hasProAccess else { return }
        ReviewPromptPolicy.notePaywallDeclined()
    }

    /// Sends `paywall.view` with where the sheet was opened from, once per sheet: a page pushed over it and popped
    /// again is not a second view.
    private func reportShownOnce() {
        guard !hasReportedShown else { return }
        hasReportedShown = true
        MidgarPaywallMoments.noteShown(placement: placement)
    }

    @objc private func proStateChanged() {
        let arrived = !heldPro
        heldPro = ProAccess.shared.isPro
        guard heldPro else { return }
        if onAccess != nil, !hasCarriedOn, presentingViewController != nil {
            finishWithAccess()
            return
        }
        if arrived { hero.celebrate() }
        priceNoteLabel.isHidden = true
        purchaseButton.isHidden = true
        restoreButton.isHidden = true
        weekButton.isEnabled = false
        statusLabel.text = nil
    }

    /// The symbol of the gate that opened the sheet. Opened by hand it has none, and the person's machines hang.
    private var gateSymbol: String? {
        switch lead {
        case .general: nil
        case .delegate: DelegateEntryPoint.symbol
        case .steer: ProSteering.perk.symbol
        case .activities: ProOffer.activitySymbol
        case .decision: "checkmark.shield"
        }
    }

    private var heroSubject: ProStage.Subject {
        ProStage.subject(gate: gateSymbol, machines: ProStage.Machine.saved(in: traitCollection))
    }

    /// Dresses the hero in the theme and the appearance the sheet wears now.
    private func dressHero() {
        hero.show(heroSubject, inks: ProStage.Inks(traitCollection))
    }

    /// A hero that has scrolled away, its light with it, holds its frame until it is back.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let stage = hero.view
        let lightEnds = stage.convert(stage.bounds, to: scrollView).maxY + stage.bleed.bottom
        stage.isOutOfSight = lightEnds < scrollView.bounds.minY
    }

    private func heroTitleText(isPro: Bool) -> String {
        switch lead {
        case .general: ProPersonalDetails.headline(facts, isPro: isPro)
        case .delegate: DelegateProGate.requirement
        case .steer: ProSteering.headline
        case .activities: ProActivityNote.sheetHeadline
        case .decision: ProSteering.decisionHeadline
        }
    }

    private func heroBodyText(isPro: Bool) -> String? {
        switch lead {
        case .general: ProPersonalDetails.subline(facts, isPro: isPro)
        case .delegate: DelegateProGate.pitch
        case .steer: ProSteering.pitch
        case .activities: ProActivityNote.sheetPitch
        case .decision: ProSteering.decisionPitch
        }
    }

    /// The command an agent is waiting on, in a plate under the headline, so the person sees what their press would
    /// have let through; nil for every other lead.
    private var waitingPlate: UIView? {
        guard case .decision(let command, let isCommand) = lead, !command.isEmpty else { return nil }
        let caption = UILabel()
        caption.text = ProSteering.decisionWaiting.uppercased(with: .current)
        caption.font = Theme.Ramp.font(.panelFootnote)
        caption.textColor = Theme.Color.secondaryLabel
        let words = UILabel()
        words.text = command
        words.font = Theme.Ramp.font(isCommand ? .code : .answer)
        words.textColor = Theme.Color.label
        words.numberOfLines = 0
        let column = UIStackView(arrangedSubviews: [caption, words])
        column.axis = .vertical
        column.spacing = 4
        column.isLayoutMarginsRelativeArrangement = true
        column.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14)
        column.backgroundColor = Theme.Color.groupedSurface
        column.layer.cornerRadius = 12
        column.layer.cornerCurve = .continuous
        column.isAccessibilityElement = true
        column.accessibilityLabel = "\(ProSteering.decisionWaiting): \(command)"
        return column
    }

    private func build() {
        let stage = hero.view
        stage.bleed = UIEdgeInsets(
            top: Theme.Spacing.l, left: Theme.Spacing.l, bottom: MidgarHeroView.standardBleed.bottom,
            right: Theme.Spacing.l)
        stage.heightAnchor.constraint(equalToConstant: ProStage.height).isActive = true

        let heroTitle = UILabel()
        let isPro = ProAccess.shared.isPro
        heroTitle.text = heroTitleText(isPro: isPro)
        heroTitle.font = Theme.Ramp.font(.cardTitle)
        heroTitle.textAlignment = .center
        heroTitle.numberOfLines = 0

        let heroBody = UILabel()
        heroBody.text = heroBodyText(isPro: isPro)
        heroBody.isHidden = heroBody.text == nil
        heroBody.font = Theme.Ramp.font(.panelLabel)
        heroBody.textColor = Theme.Color.secondaryLabel
        heroBody.textAlignment = .center
        heroBody.numberOfLines = 0

        let heroStack = UIStackView(arrangedSubviews: [stage, heroTitle, heroBody] + [waitingPlate].compactMap { $0 })
        heroStack.axis = .vertical
        heroStack.spacing = Theme.Spacing.s

        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(heroStack)
        stack.setCustomSpacing(Theme.Spacing.xl, after: heroStack)
        if let endsAt = ProAccess.shared.proWeekEndsAt {
            let running = UILabel()
            running.text =
                ProAccess.shared.steeringIsPro
                ? ProSteering.weekRunningLine(endsAt: endsAt) : ProWeek.runningLine(endsAt: endsAt)
            running.font = Theme.Ramp.font(.panelLabel)
            running.textColor = Theme.Color.accent
            running.textAlignment = .center
            running.numberOfLines = 0
            stack.addArrangedSubview(running)
            stack.setCustomSpacing(Theme.Spacing.xl, after: running)
        }

        for perk in ProPersonalDetails.perks(
            facts, liveActivities: true, steering: ProAccess.shared.steeringIsPro,
            activityFirst: lead.leadsWithActivities)
        {
            stack.addArrangedSubview(featureRow(symbol: perk.symbol, text: perk.text))
        }

        purchaseButton.addTarget(self, action: #selector(purchaseTapped), for: .touchUpInside)
        stack.setCustomSpacing(Theme.Spacing.xl, after: stack.arrangedSubviews.last!)
        if offersWeek {
            let card = weekCard()
            stack.addArrangedSubview(card)
            stack.setCustomSpacing(Theme.Spacing.m, after: card)
        }
        priceNoteLabel.font = Theme.Ramp.font(.panelLabel)
        priceNoteLabel.textColor = Theme.Color.accent
        priceNoteLabel.textAlignment = .center
        priceNoteLabel.numberOfLines = 0
        priceNoteLabel.isHidden = true
        stack.addArrangedSubview(priceNoteLabel)
        stack.addArrangedSubview(purchaseButton)

        restoreButton.setTitle(String(localized: "Restore purchases"), for: .normal)
        restoreButton.titleLabel?.font = Theme.Ramp.font(.panelFootnote)
        restoreButton.addTarget(self, action: #selector(restoreTapped), for: .touchUpInside)
        restoreButton.isHidden = ProAccess.shared.isPro
        stack.addArrangedSubview(restoreButton)

        statusLabel.font = Theme.Ramp.font(.panelFootnote)
        statusLabel.textColor = Theme.Color.secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        stack.addArrangedSubview(statusLabel)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .always
        scroll.addSubview(stack)
        view.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.l),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.xl),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Theme.Spacing.l),
        ])
    }

    /// The week as its own card: what it opens, that it costs nothing and what happens after, then the button that starts it.
    private func weekCard() -> UIView {
        let title = UILabel()
        title.text = ProWeek.offerTitle
        title.font = Theme.Ramp.font(.cardTitle)
        title.textAlignment = .center
        title.numberOfLines = 0
        title.accessibilityTraits = .header

        let body = UILabel()
        body.text = ProAccess.shared.steeringIsPro ? ProSteering.weekOfferBody : ProWeek.offerBody
        body.font = Theme.Ramp.font(.panelFootnote)
        body.textColor = Theme.Color.secondaryLabel
        body.textAlignment = .center
        body.numberOfLines = 0

        weekButton.addTarget(self, action: #selector(startWeekTapped), for: .touchUpInside)
        weekButton.accessibilityIdentifier = "pro.startWeek"

        let column = UIStackView(arrangedSubviews: [title, body, weekButton])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        column.setCustomSpacing(Theme.Spacing.m, after: body)
        column.isLayoutMarginsRelativeArrangement = true
        column.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: Theme.Spacing.l, leading: Theme.Spacing.l, bottom: Theme.Spacing.l, trailing: Theme.Spacing.l)
        column.backgroundColor = Theme.Color.groupedSurface
        column.layer.cornerRadius = Theme.Radius.card
        column.layer.cornerCurve = .continuous
        return column
    }

    @objc private func startWeekTapped() {
        let servers = ConnectionController.shared.savedProfiles.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }.count
        guard ProAccess.shared.startProWeek(servers: servers) else { return }
        Theme.Haptics.success()
        finishWithAccess()
    }

    /// Celebrates, then closes the sheet and carries on with whatever brought the person here. The offer answers no
    /// more presses while the celebration is watched; the close button and a swipe still close at once.
    private func finishWithAccess() {
        guard !hasCarriedOn else { return }
        hasCarriedOn = true
        owed = onAccess
        stack.isUserInteractionEnabled = false
        let watched = hero.celebrate()
        farewell = Task { [weak self] in
            if let watched { try? await Task.sleep(for: watched) }
            guard !Task.isCancelled else { return }
            self?.leave()
        }
    }

    /// Closes the sheet and then runs what is owed, whoever closed it.
    private func leave() {
        farewell?.cancel()
        dismiss(animated: true) { self.payOwed() }
    }

    private func payOwed() {
        let owed = owed
        self.owed = nil
        owed?()
    }

    private func featureRow(symbol: String, text: String) -> UIView {
        let icon = UIImageView(
            image: UIImage(
                systemName: symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)))
        icon.tintColor = Theme.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.setContentHuggingPriority(.required, for: .horizontal)

        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelLabel)
        label.numberOfLines = 0

        let row = UIStackView(arrangedSubviews: [icon, label])
        row.axis = .horizontal
        row.spacing = Theme.Spacing.m
        row.alignment = .top
        NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 26)])
        return row
    }

    private func load() async {
        if ProAccess.shared.isPro {
            purchaseButton.isHidden = true
        } else {
            purchaseButton.isEnabled = false
            purchaseButton.setLoading(true)
        }
        let pro = await ProAccess.shared.proProduct()
        proProduct = pro
        if !ProAccess.shared.isPro {
            purchaseButton.setLoading(false)
            if let pro {
                purchaseButton.isEnabled = true
                purchaseButton.setTitle(String(localized: "Unlock Pro · \(pro.displayPrice)"))
                statusLabel.text = nil
                showPriceNote(price: pro.displayPrice)
            } else {
                #if DEBUG
                if let price = ProcessInfo.processInfo.environment["TAILSCODE_DEBUG_PRICE"] { showPriceNote(price: price) }
                #endif
                purchaseButton.isEnabled = true
                purchaseButton.setTitle(String(localized: "Store unavailable — tap to retry"))
                statusLabel.text = String(
                    localized: "Couldn't reach the App Store. Check your connection and try again.")
            }
        }
    }

    /// Says beside the button that Pro's price goes up, while that is true (`ProPriceNote`).
    private func showPriceNote(price: String) {
        let shows = ProPriceNote.appliesToPurchase(isPro: ProAccess.shared.isPro, sellsPro: ProAccess.shared.sellsPro)
        priceNoteLabel.text = shows ? ProPriceNote.purchaseLine(price: price) : nil
        priceNoteLabel.isHidden = !shows
    }

    @objc private func purchaseTapped() {
        guard let proProduct else {
            Theme.Haptics.tap()
            statusLabel.text = nil
            Task { await load() }
            return
        }
        Theme.Haptics.tap()
        hero.pulse()
        purchaseButton.setLoading(true)
        Task {
            defer { purchaseButton.setLoading(false) }
            do {
                switch try await ProAccess.shared.purchase(proProduct) {
                case .success:
                    Theme.Haptics.success()
                    finishWithAccess()
                case .pending:
                    statusLabel.text = String(
                        localized: "Waiting for approval — Pro unlocks automatically once approved.")
                case .unverified:
                    statusLabel.text = String(
                        localized: "Purchase couldn't be verified — try Restore purchases later.")
                    Theme.Haptics.error()
                case .cancelled:
                    break
                }
            } catch {
                statusLabel.text = error.localizedDescription
                Theme.Haptics.error()
            }
        }
    }

    @objc private func restoreTapped() {
        Theme.Haptics.tap()
        hero.pulse()
        restoreButton.isEnabled = false
        statusLabel.text = String(localized: "Restoring…")
        Task {
            defer { restoreButton.isEnabled = true }
            do {
                switch try await ProAccess.shared.restore() {
                case .restored:
                    Theme.Haptics.success()
                    finishWithAccess()
                case .nothingFound:
                    statusLabel.text = String(localized: "No previous purchase found for this Apple ID.")
                case .cancelled:
                    statusLabel.text = nil
                }
            } catch {
                statusLabel.text = error.localizedDescription
            }
        }
    }

    @objc private func close() { leave() }
}

/// A button that can show it is working and change its title, whichever style it is drawn in.
@MainActor
protocol WorkingButton: UIButton {
    func setLoading(_ loading: Bool)
    func setTitle(_ title: String)
}

extension PrimaryButton: WorkingButton {}
extension SecondaryButton: WorkingButton {}
