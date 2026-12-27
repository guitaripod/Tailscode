import MidgarCommerce
import MidgarCore
import MidgarStage
import StoreKit
import TailscodeCore
import UIKit

/// The Pro sheet. Shown only when a gate is touched or the Settings row is tapped — never on launch, never on a timer.
/// It leads with the person (`ProPersonalDetails`), reads their own use back to them as a receipt and lists what they
/// get; nothing on it asks for anything. A copy that never had a Pro week is offered one here, as the primary action,
/// with the plans beside it (`ProPlanButtons`); whichever the person takes, the thing that brought them here carries
/// on. A copy that pays by the year or the month reads where it stands and how to reach its subscription
/// (`ProPlans.statusLine`), and one that pays by the month is still offered the year and the one payment. Its top is
/// the stage every Midgar app shares, dressed by `ProStage` as a tour of Pro: a card for each perk, the one a gate
/// sells in front, with a line under the headline that names the card in front and a list whose rows bring their cards.
/// The plans stay in place at the foot of the sheet with their prices on the buttons. The stage swells when the person
/// reaches for the purchase or a restore and celebrates when Pro arrives, and the sheet lets that be watched before it
/// closes itself.
@MainActor
final class ProUpgradeViewController: UIViewController, UIScrollViewDelegate {
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let offersWeek = ProAccess.shared.canStartProWeek
    private lazy var planButtons = ProPlanButtons(leads: !offersWeek, restore: restoreButton)
    private let weekButton = PrimaryButton(title: ProWeek.startTitle)
    private let restoreButton = ProPlanButtons.link(String(localized: "Restore purchases"), color: Theme.Color.accent)
    private let statusLabel = UILabel()
    /// How a copy that pays by the year or the month stands (`ProPlans.statusLine`).
    private lazy var standingLine = accentLine("")
    private let lead: Lead
    private let facts = ProPersonalDetails.Facts.onThisDevice
    private let placement: MidgarSignal.Placement
    private var hasReportedShown = false
    private let onAccess: (() -> Void)?
    /// Set once what brought the person here has been carried on, so a purchase and the store's own news of it never
    /// run it twice.
    private var hasCarriedOn = false
    private lazy var hero = ProHero(heroSubject, inks: ProStage.Inks(traitCollection))
    private lazy var perks = ProPersonalDetails.perks(
        facts, liveActivities: true, activityFirst: lead.leadsWithActivities)
    private lazy var caption = ProTourCaption(stops: tourStops)
    private lazy var perkList = ProPerkList(perks.map { ($0.symbol, $0.text) })
    private lazy var bar = ProPurchaseBar([planButtons, statusLabel])
    private var scrollEndsAtBar: NSLayoutConstraint?
    private var scrollEndsAtFoot: NSLayoutConstraint?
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
        /// An avatar of a pack was given to something, or the whole pack to everything.
        case avatars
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
            case .general, .delegate, .avatars: false
            case .steer, .activities, .decision: true
            }
        }

        /// Whether the second running turn is why the sheet is here, so the card it could not keep leads the perks.
        var leadsWithActivities: Bool {
            if case .activities = self { return true }
            return false
        }

        /// What the gate that opened the sheet sells, whose card the hero's tour starts on.
        var benefit: ProStage.Benefit? {
            switch self {
            case .general: nil
            case .delegate: .delegate
            case .avatars: .avatars
            case .steer, .decision: .steering
            case .activities: .activities
            }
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
            if Self.opensTall(lead: lead) { sheet.selectedDetentIdentifier = .large }
        }
        presenter.present(nav, animated: true)
    }

    /// Whether the sheet opens at its full height: whenever there is something to take, so the tour, the price and
    /// the purchase are all in the first screenful. A copy with no plan left to take is shown what it has on a half sheet.
    static func opensTall(lead: Lead) -> Bool {
        ProAccess.shared.offersPlans || lead.asksForAction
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
        standingLine.text = ProPlans.statusLine(ProAccess.shared.standing)
        restoreButton.isHidden = true
        weekButton.isEnabled = false
        say(nil)
        showBar(ProAccess.shared.offersPlans && !arrived)
    }

    /// A tour of the perks the sheet lists, in their order, on the card of what the gate that opened it sells.
    private var heroSubject: ProStage.Subject {
        ProStage.tour(
            of: perks.map(\.symbol), leading: lead.benefit, machines: ProStage.Machine.saved(in: traitCollection))
    }

    /// The tour's cards as the caption names them, in the order they hang.
    private var tourStops: [ProTourCaption.Stop] {
        guard case .tour(let tour) = heroSubject else { return [] }
        return tour.stops.compactMap { benefit in
            perks.first { ProStage.Benefit(perkSymbol: $0.symbol) == benefit }
                .map { ProTourCaption.Stop(benefit: benefit, symbol: $0.symbol, text: $0.text) }
        }
    }

    /// Ties the caption and the list to the hero: both follow the card in front, a tap on the caption moves the hand
    /// on and a tap on a row brings its card and scrolls back up to it. A hero that cannot draw leaves the caption to
    /// step through the perks by itself.
    private func joinTour() {
        perkList.mark(tourStops.first?.benefit)
        hero.onFront = { [weak self] benefit in
            self?.caption.show(benefit)
            self?.perkList.mark(benefit)
        }
        caption.addTarget(self, action: #selector(captionTapped), for: .touchUpInside)
        caption.onStepBack = { [weak self] benefit in self?.turn(to: benefit) }
        perkList.onPick = { [weak self] benefit in
            guard let self else { return }
            Theme.Haptics.tap()
            turn(to: benefit)
            scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
        }
    }

    @objc private func captionTapped() {
        Theme.Haptics.tap()
        if hero.view.isRunning {
            hero.advance()
        } else if let next = caption.following {
            turn(to: next)
        }
    }

    private func turn(to benefit: ProStage.Benefit) {
        guard hero.view.isRunning else {
            caption.show(benefit)
            perkList.mark(benefit)
            return
        }
        hero.bring(benefit)
    }

    /// Keeps the purchase bar at the foot of the sheet, or takes it away where there is nothing left to buy and lets
    /// what scrolls reach the foot.
    private func showBar(_ shows: Bool) {
        bar.isHidden = !shows
        scrollEndsAtFoot?.isActive = false
        scrollEndsAtBar?.isActive = false
        (shows ? scrollEndsAtBar : scrollEndsAtFoot)?.isActive = true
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
        case .avatars: AvatarGate.requirement
        case .steer: ProSteering.headline
        case .activities: ProActivityNote.sheetHeadline
        case .decision: ProSteering.decisionHeadline
        }
    }

    private func heroBodyText(isPro: Bool) -> String? {
        switch lead {
        case .general: ProPersonalDetails.subline(facts, isPro: isPro)
        case .delegate: DelegateProGate.pitch
        case .avatars: AvatarGate.pitch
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
        stage.heightAnchor.constraint(equalToConstant: tourStops.isEmpty ? ProStage.height : ProStage.tourHeight).isActive = true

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

        let heroStack = UIStackView(
            arrangedSubviews: [stage, heroTitle] + [receipt].compactMap { $0 } + [heroBody] + [waitingPlate].compactMap { $0 })
        heroStack.axis = .vertical
        heroStack.spacing = Theme.Spacing.s
        if !tourStops.isEmpty, let last = heroStack.arrangedSubviews.last {
            heroStack.setCustomSpacing(Theme.Spacing.l, after: last)
            heroStack.addArrangedSubview(caption)
            joinTour()
        }

        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(heroStack)
        stack.setCustomSpacing(Theme.Spacing.xl, after: heroStack)
        if let used = ProAccess.shared.proWeekDaysUsed {
            let running = accentLine(ProWeek.runningLine(used: used))
            stack.addArrangedSubview(running)
            stack.setCustomSpacing(Theme.Spacing.xl, after: running)
        }
        if isPro, let line = ProPlans.statusLine(ProAccess.shared.standing) {
            standingLine.text = line
            let card = subscriptionCard()
            stack.addArrangedSubview(card)
            stack.setCustomSpacing(Theme.Spacing.xl, after: card)
        }

        if offersWeek {
            let card = weekCard()
            stack.addArrangedSubview(card)
            stack.setCustomSpacing(Theme.Spacing.xl, after: card)
        }
        stack.addArrangedSubview(perkList)

        planButtons.onBuy = { [weak self] product, button in self?.buy(product, from: button) }
        planButtons.onRetry = { [weak self] in
            Theme.Haptics.tap()
            Task { await self?.load() }
        }

        restoreButton.addTarget(self, action: #selector(restoreTapped), for: .touchUpInside)
        restoreButton.isHidden = isPro

        statusLabel.font = Theme.Ramp.font(.panelFootnote)
        statusLabel.textColor = Theme.Color.secondaryLabel
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .always
        scroll.addSubview(stack)
        view.addSubview(scroll)
        view.addSubview(bar)
        scrollEndsAtBar = scroll.bottomAnchor.constraint(equalTo: bar.topAnchor)
        scrollEndsAtFoot = scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        showBar(ProAccess.shared.offersPlans)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.l),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.xl),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: Theme.Spacing.l),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -Theme.Spacing.l),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Theme.Spacing.l),
        ])
    }

    /// The person's own use under the headline (`ProPersonalDetails.receipt`), with the turns when a gate's own words
    /// lead the sheet and so do not count them; nil until there is something worth counting.
    private var receipt: UIView? {
        var turnsAreSaid = false
        if case .general = lead { turnsAreSaid = true }
        let lines = ProPersonalDetails.receipt(facts, headlineCountsTurns: turnsAreSaid)
        guard !lines.isEmpty else { return nil }
        let label = UILabel()
        label.text = lines.joined(separator: "\n")
        label.font = Theme.Ramp.font(.panelLabel)
        label.textColor = Theme.Color.label
        label.textAlignment = .center
        label.numberOfLines = 0
        label.accessibilityIdentifier = "pro.receipt"
        return label
    }

    private func accentLine(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.Ramp.font(.panelLabel)
        label.textColor = Theme.Color.accent
        label.textAlignment = .center
        label.numberOfLines = 0
        return label
    }

    /// Where a copy that pays by the year or the month stands, with the way to the store's own page for the subscription.
    private func subscriptionCard() -> UIView {
        let manage = SecondaryButton(title: ProPlans.manageTitle)
        manage.addTarget(self, action: #selector(manageTapped), for: .touchUpInside)
        manage.accessibilityIdentifier = "pro.manage"
        let column = UIStackView(arrangedSubviews: [standingLine, manage])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        return column
    }

    @objc private func manageTapped() {
        Theme.Haptics.tap()
        ProSubscriptionDoor.open(from: view.window?.windowScene)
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
        body.text = ProWeek.offerBody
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
        bar.isUserInteractionEnabled = false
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

    private func load() async {
        guard ProAccess.shared.offersPlans else { return }
        planButtons.show(ProAccess.Plans(), isLoading: true)
        let plans = await ProAccess.shared.plans()
        planButtons.show(plans)
        say(plans.isEmpty ? String(localized: "Couldn't reach the App Store. Check your connection and try again.") : nil)
    }

    /// What the store last said, under the plans. With nothing to say the line gives up its room in the bar.
    private func say(_ words: String?) {
        statusLabel.text = words
        statusLabel.isHidden = words == nil
    }

    private func buy(_ product: StoreProduct, from button: UIButton & WorkingButton) {
        Theme.Haptics.tap()
        hero.pulse()
        planButtons.setBusy(true, on: button)
        Task {
            defer { planButtons.setBusy(false, on: button) }
            do {
                switch try await ProAccess.shared.purchase(product, confirmIn: view.window?.windowScene) {
                case .success:
                    Theme.Haptics.success()
                    finishWithAccess()
                case .pending:
                    say(String(localized: "Waiting for approval — Pro unlocks automatically once approved."))
                case .unverified:
                    say(String(localized: "Purchase couldn't be verified — try Restore purchases later."))
                    Theme.Haptics.error()
                case .cancelled:
                    break
                }
            } catch {
                say(error.localizedDescription)
                Theme.Haptics.error()
            }
        }
    }

    @objc private func restoreTapped() {
        Theme.Haptics.tap()
        hero.pulse()
        restoreButton.isEnabled = false
        say(String(localized: "Restoring…"))
        Task {
            defer { restoreButton.isEnabled = true }
            do {
                switch try await ProAccess.shared.restore() {
                case .restored:
                    Theme.Haptics.success()
                    finishWithAccess()
                case .nothingFound:
                    say(String(localized: "No previous purchase found for this Apple ID."))
                case .cancelled:
                    say(nil)
                }
            } catch {
                say(error.localizedDescription)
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
