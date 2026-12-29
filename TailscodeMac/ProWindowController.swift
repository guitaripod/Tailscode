import AppKit
import MidgarCommerce
import MidgarCore
import MidgarStage
import TailscodeCore

/// The Pro window, opened by hand — from the menu, or from the one gate in the app when somebody reaches for a second
/// machine. Never on launch, never on a timer, and never in front of work: an open-source app that nags is a fork
/// waiting to happen. It leads with the person (`ProPersonalDetails`), reads their own use back to them as a receipt
/// and lists what they get; nothing on it asks for anything. A copy that never had a Pro week is offered one here as
/// the default button, with the plans beside it (`ProPlans`); a copy that pays by the year or the month reads where it
/// stands, and one that pays by the month is still offered the year and the one payment. Its top is the stage every
/// Midgar app shares, dressed by `ProStage`: it swells when the person reaches for the purchase or a restore and
/// celebrates when Pro arrives, and a window that closes itself lets that be watched first.
@MainActor
final class ProWindowController: NSWindowController {
    private static let openingWidth: CGFloat = 460
    private static let smallestContent = NSSize(width: 420, height: 240)
    /// Not `TailscodePro`: earlier builds let this window take its size from a view that had none, so it
    /// opened as a bare title bar and remembered that frame under the old name.
    private static let frameName = "TailscodePro2"

    private let column = FillingStack(views: [])
    private let scroll = NSScrollView()
    private let purchase = RowKit.ActionButton(title: ProOffer.title) {}
    private let monthly = RowKit.ActionButton(title: ProOffer.title) {}
    private let single = RowKit.ActionButton(title: ProOffer.title) {}
    private let restore = RowKit.ActionButton(title: ProOffer.restoreTitle) {}
    private let status = RowKit.wrapping(
        "", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
    private var plans = ProAccess.Plans()
    /// Whether a plan is the page's default button, which it is not while the week is offered.
    private var planLeads = false
    private var onAccess: (@MainActor () -> Void)?
    private var placement: MidgarSignal.Placement?
    private var hasChosenSize = false
    private var sizedToPage: CGFloat?
    private var isLoading = false
    private let hero = ProHero(ProStage.Subject.onThisMac, inks: ProStage.Inks(ThemePalette.appearance))
    /// What still has to run once the window has gone, from Pro arriving until it has.
    private var owed: (@MainActor () -> Void)?
    private var farewell: Task<Void, Never>?
    /// Whether Pro was held when the store last had news, so only its arrival is celebrated.
    private var heldPro = ProAccess.shared.isPro
    private var appearanceWatch: NSKeyValueObservation?

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.openingWidth, height: 560),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = ProOffer.title
        window.isReleasedWhenClosed = false
        window.contentMinSize = Self.smallestContent
        MacTheme.Chrome.adopt(window)
        super.init(window: window)
        hero.view.bleed = NSEdgeInsets(
            top: MacTheme.Spacing.l, left: MacTheme.Spacing.l, bottom: MidgarHeroView.standardBleed.bottom,
            right: MacTheme.Spacing.l)
        hero.view.heightAnchor.constraint(equalToConstant: ProStage.height).isActive = true
        appearanceWatch = window.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.dressHero() }
        }
        window.contentView = makeContent()
        window.center()
        hasChosenSize = window.rememberFrame(as: Self.frameName)
        MacGuide.install(in: window) { .pro }
        restore.setAction { [weak self] in self?.restorePurchases() }
        status.isHidden = true
        monthly.isHidden = true
        single.isHidden = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(proChanged), name: ProAccess.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(repaint), name: MacTheme.Chrome.didRepaint, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(closed), name: NSWindow.willCloseNotification, object: window)
    }

    /// A window closed without Pro forgets what it would have carried on with: an Ask to Buy approved
    /// hours later must not suddenly save a server or open Delegate.
    @objc private func closed() {
        onAccess = nil
        noteDeclinedGateIfNeeded()
        farewell?.cancel()
        farewell = nil
        guard let owed else { return }
        self.owed = nil
        Task { @MainActor in owed() }
    }

    /// Dresses the hero in the theme and the appearance the window wears now, with the machines saved now.
    private func dressHero() {
        guard let window else { return }
        hero.show(ProStage.Subject.onThisMac, inks: ProStage.Inks(window.effectiveAppearance))
    }

    /// A hero that has scrolled away, its light with it, holds its frame until it is back.
    @objc private func scrolled() {
        let stage = hero.view
        let clip = scroll.contentView
        stage.isOutOfSight = stage.convert(stage.bounds, to: clip).maxY + stage.bleed.bottom < clip.bounds.minY
    }

    /// A window that a limit or a feature opened, closed without Pro, holds the review ask for this run
    /// (`ReviewPromptPolicy`); one opened from the menu, Settings or Home declines nothing.
    private func noteDeclinedGateIfNeeded() {
        defer { placement = nil }
        guard placement == .limit || placement == .feature, !ProAccess.shared.hasProAccess else { return }
        ReviewPromptPolicy.notePaywallDeclined()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        MidgarSignals.noteScreen("paywall")
    }

    /// A colour handed to a label is the theme it was handed under, and this window lives for the
    /// whole session — so a theme picked while it is open rebuilds the page around the buttons it
    /// already has, which keep their titles, their prices and whatever the status line was saying.
    @objc private func repaint() {
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        window?.contentView = makeContent()
        status.textColor = MacTheme.Color.secondaryLabel
        followPage()
    }

    /// Brings the window forward and sends `paywall.view` with `placement`, where it was opened from.
    /// A window already on screen is the same view brought forward, not a second one, so it is
    /// counted once, as the iPhone's sheet is.
    /// - Parameter onAccess: What brought the person here, carried on with once Pro is open — by the
    ///   week, a purchase or a restore — after this window has gone. Opened by hand, nothing waits
    ///   and the window stays to say what the person now has.
    func present(placement: MidgarSignal.Placement, onAccess: (@MainActor () -> Void)? = nil) {
        self.onAccess = onAccess
        self.placement = placement
        heldPro = ProAccess.shared.isPro
        dressHero()
        if window?.isVisible != true {
            MidgarPaywallMoments.noteShown(placement: placement)
            fitToPage()
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        Task { await load() }
    }

    /// Sizes a window nobody has resized to its page: as tall as the page is, never taller than
    /// the screen has room for, with the scroll view taking whatever does not fit.
    private func fitToPage() {
        guard let window, !hasChosenSize else { return }
        hasChosenSize = true
        window.setContentSize(NSSize(width: Self.openingWidth, height: Self.smallestContent.height))
        let height = pageHeight(in: window)
        window.setContentSize(NSSize(width: Self.openingWidth, height: height))
        window.center()
        sizedToPage = height
    }

    /// Keeps a window this page sized at the page's height as the page changes — a status line under
    /// the buttons, the offer giving way to what the person now has — growing and shrinking from its
    /// top edge. A window the person resized is theirs and stays as they left it.
    private func followPage() {
        guard let window, let sizedToPage,
            abs(window.contentRect(forFrameRect: window.frame).height - sizedToPage) < 1
        else { return }
        let height = pageHeight(in: window)
        guard abs(height - sizedToPage) >= 1 else { return }
        let content = NSRect(x: 0, y: 0, width: window.contentRect(forFrameRect: window.frame).width, height: height)
        var frame = window.frameRect(forContentRect: content)
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        window.setFrame(frame, display: true, animate: window.isVisible)
        self.sizedToPage = height
    }

    /// How tall the content has to be to show the whole page at the window's width, within the
    /// screen's room and never under the window's smallest size.
    private func pageHeight(in window: NSWindow) -> CGFloat {
        window.contentView?.layoutSubtreeIfNeeded()
        let room = (window.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        return min(max(column.frame.height, Self.smallestContent.height), room - 160)
    }

    private func makeContent() -> NSView {
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.l, left: MacTheme.Spacing.l, bottom: MacTheme.Spacing.l,
            right: MacTheme.Spacing.l)
        column.translatesAutoresizingMaskIntoConstraints = false

        let facts = ProPersonalDetails.Facts.onThisMac
        let isPro = ProAccess.shared.isPro
        dressHero()
        column.addArrangedSubview(hero.view)
        column.addArrangedSubview(
            RowKit.wrapping(
                ProPersonalDetails.headline(facts, isPro: isPro), font: MacTheme.Ramp.font(.cardTitle),
                color: MacTheme.Color.label))
        for line in ProPersonalDetails.receipt(facts) {
            column.addArrangedSubview(RowKit.wrapping(line, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.label))
        }
        if let subline = ProPersonalDetails.subline(facts, isPro: isPro) {
            column.addArrangedSubview(
                RowKit.wrapping(subline, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.secondaryLabel))
        }
        for perk in ProPersonalDetails.perks(facts) {
            column.addArrangedSubview(perkRow(perk))
        }

        if isPro, let line = ProPlans.statusLine(ProAccess.shared.standing) { addSubscription(line) }
        if ProAccess.shared.offersPlans { addOffer() }

        let clip = RowKit.FlippedClip()
        clip.drawsBackground = false
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
        scroll.contentView = clip
        scroll.documentView = column
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = MacTheme.Color.canvas
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(scroll)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            column.topAnchor.constraint(equalTo: clip.topAnchor),
            column.widthAnchor.constraint(equalTo: clip.widthAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    /// What a copy with a plan left to take is asked, once: the week as the first button when it was
    /// never started, the plans after it, and the way to restore under both.
    private func addOffer() {
        if let last = column.arrangedSubviews.last { column.setCustomSpacing(MacTheme.Spacing.xl, after: last) }
        let offersWeek = ProAccess.shared.canStartProWeek
        if offersWeek {
            column.addArrangedSubview(
                RowKit.label(ProWeek.offerTitle, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label))
            column.addArrangedSubview(
                RowKit.wrapping(ProWeek.offerBody, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.secondaryLabel))
            let week = RowKit.ActionButton(title: ProWeek.startTitle) { [weak self] in self?.startWeek() }
            prominent(week)
            column.addArrangedSubview(week)
            column.setCustomSpacing(MacTheme.Spacing.s, after: week)
        } else if let used = ProAccess.shared.proWeekDaysUsed {
            column.addArrangedSubview(
                RowKit.wrapping(
                    ProWeek.runningLine(used: used), font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.accent))
        }
        planLeads = !offersWeek
        addPlans()
        column.addArrangedSubview(status)
        restore.bezelStyle = .inline
        column.addArrangedSubview(inlineRow([restore, link(ProPlans.termsTitle, ProPlans.termsURL), link(ProPlans.privacyTitle, ProPlans.privacyURL)]))
    }

    /// The plans (`ProPlans`): by the year, one payment, which for a copy from before 2.0 is the unlock it was promised at
    /// its own price, and by the month, each with what there is to know about it said under its button.
    private func addPlans() {
        let yearlyNote = RowKit.wrapping(
            ProPlans.yearlyCaption, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        yearlyNote.isHidden = plans.yearly == nil
        let monthlyNote = RowKit.wrapping(
            ProPlans.monthlyCaption, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        monthlyNote.isHidden = plans.monthly == nil
        let earlyNote = RowKit.wrapping(
            plans.earlyEnds.map(ProPlans.earlyCaption(until:)) ?? "", font: MacTheme.Ramp.font(.panelFootnote),
            color: MacTheme.Color.accent)
        earlyNote.isHidden = plans.early == nil || plans.earlyEnds == nil
        let onceNote = RowKit.wrapping(
            ProPlans.onceCaption() ?? "", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        onceNote.isHidden = onceNote.stringValue.isEmpty || (plans.once == nil && plans.early == nil)
        for button in [purchase, monthly, single] {
            button.controlSize = .large
            button.keyEquivalent = ""
            button.bezelColor = nil
        }
        if planLeads { prominent(plans.early == nil ? purchase : single) }
        column.addArrangedSubview(purchase)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: purchase)
        column.addArrangedSubview(yearlyNote)
        column.addArrangedSubview(single)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: single)
        column.addArrangedSubview(earlyNote)
        column.addArrangedSubview(onceNote)
        column.addArrangedSubview(monthly)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: monthly)
        column.addArrangedSubview(monthlyNote)
    }

    /// Where a copy that pays by the year or the month stands, with the way to the store's own page for the subscription.
    private func addSubscription(_ line: String) {
        if let last = column.arrangedSubviews.last { column.setCustomSpacing(MacTheme.Spacing.xl, after: last) }
        column.addArrangedSubview(RowKit.wrapping(line, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.accent))
        let manage = RowKit.ActionButton(title: ProPlans.manageTitle) { NSWorkspace.shared.open(ProPlans.manageURL) }
        manage.controlSize = .large
        column.addArrangedSubview(manage)
    }

    private func link(_ title: String, _ url: URL) -> NSButton {
        let button = RowKit.ActionButton(title: title) { NSWorkspace.shared.open(url) }
        button.bezelStyle = .inline
        return button
    }

    private func inlineRow(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = MacTheme.Spacing.s
        return row
    }

    /// The button the page leads to: the accent, large, and the one Return presses.
    private func prominent(_ button: NSButton) {
        button.controlSize = .large
        button.bezelColor = MacTheme.Color.accent
        button.keyEquivalent = "\r"
    }

    private func perkRow(_ perk: ProOffer.Perk) -> NSView {
        let symbol = NSImageView()
        symbol.image = NSImage(systemSymbolName: perk.symbol, accessibilityDescription: nil)
        symbol.contentTintColor = MacTheme.Color.accent
        symbol.translatesAutoresizingMaskIntoConstraints = false
        symbol.widthAnchor.constraint(equalToConstant: 20).isActive = true
        let text = RowKit.wrapping(
            perk.text, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.label)
        let row = NSStackView(views: [symbol, text])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = MacTheme.Spacing.s
        return row
    }

    /// Starts the week with as many servers kept afterwards as are saved now, then carries on with
    /// what brought the person here, or redraws the page around the week.
    private func startWeek() {
        guard owed == nil else { return }
        let servers = ServerDirectory.shared.savedProfiles.filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }.count
        guard ProAccess.shared.startProWeek(servers: servers) else { return }
        if !carryOn() { repaint() }
    }

    /// Celebrates Pro arriving, then closes the window once that has been watched and runs what
    /// brought the person here, once. Whether anything did. A window the person closes first runs it
    /// at once (`closed`).
    @discardableResult
    private func carryOn() -> Bool {
        let watched = hero.celebrate()
        guard let onAccess else { return false }
        self.onAccess = nil
        owed = onAccess
        farewell = Task { [weak self] in
            if let watched { try? await Task.sleep(for: watched) }
            guard !Task.isCancelled else { return }
            self?.leave()
        }
        return true
    }

    private func leave() {
        guard let owed else { return }
        self.owed = nil
        farewell = nil
        window?.close()
        owed()
    }

    @objc private func proChanged() {
        let arrived = !heldPro
        heldPro = ProAccess.shared.isPro
        guard heldPro else { return }
        if !(arrived && carryOn()) { repaint() }
        say("")
        if ProAccess.shared.offersPlans { Task { await load() } }
    }

    /// The line under the buttons, gone when there is nothing to say so the page does not hold a gap.
    private func say(_ text: String) {
        status.stringValue = text
        status.isHidden = text.isEmpty
        followPage()
    }

    /// Whether a purchase or a restore is waiting on the App Store, so neither button can be pressed
    /// into a second one.
    private func setBusy(_ busy: Bool) {
        purchase.isEnabled = !busy && !isLoading
        monthly.isEnabled = !busy && !isLoading
        single.isEnabled = !busy && !isLoading
        restore.isEnabled = !busy
    }

    /// Asks the App Store for the plans. The button reads "Tailscode Pro" and waits until they are priced; a store
    /// that does not answer turns it into the way to ask again, as on the iPhone.
    private func load() async {
        guard ProAccess.shared.offersPlans, !isLoading else { return }
        isLoading = true
        purchase.isEnabled = false
        monthly.isEnabled = false
        single.isEnabled = false
        say("")
        let answered = await ProAccess.shared.plans()
        isLoading = false
        guard ProAccess.shared.offersPlans else { return }
        show(answered)
    }

    /// Prices the buttons with what the store answered and rebuilds the page around them, since which plan leads and
    /// which notes stand depend on it.
    private func show(_ answered: ProAccess.Plans) {
        plans = answered
        purchase.isEnabled = true
        monthly.isEnabled = true
        single.isEnabled = true
        if let yearly = answered.yearly {
            purchase.title = ProPlans.yearlyTitle(price: yearly.displayPrice)
            purchase.setAction { [weak self] in self?.buy(yearly) }
        } else if answered.isEmpty {
            purchase.title = Localized.text("Try again")
            purchase.setAction { [weak self] in Task { await self?.load() } }
        }
        purchase.isHidden = answered.yearly == nil && !answered.isEmpty
        if let month = answered.monthly {
            monthly.title = ProPlans.monthlyTitle(price: month.displayPrice)
            monthly.setAction { [weak self] in self?.buy(month) }
        }
        monthly.isHidden = answered.monthly == nil
        if let one = answered.early ?? answered.once {
            single.title =
                answered.early == nil
                ? ProPlans.onceTitle(price: one.displayPrice) : ProPlans.earlyTitle(price: one.displayPrice)
            single.setAction { [weak self] in self?.buy(one) }
        }
        single.isHidden = answered.early == nil && answered.once == nil
        repaint()
        say(answered.isEmpty ? Localized.text("Couldn't reach the App Store. Check your connection and try again.") : "")
    }

    private func buy(_ product: StoreProduct) {
        guard owed == nil else { return }
        hero.pulse()
        say("")
        setBusy(true)
        Task {
            defer { setBusy(false) }
            do {
                switch try await ProAccess.shared.purchase(product, in: window) {
                case .success:
                    carryOn()
                case .pending:
                    say(Localized.text("Waiting on approval — this window can be closed."))
                case .cancelled:
                    break
                case .unverified:
                    say(Localized.text("That purchase could not be verified. Nothing was charged."))
                }
            } catch {
                say(error.localizedDescription)
            }
        }
    }

    private func restorePurchases() {
        guard owed == nil else { return }
        hero.pulse()
        say(Localized.text("Checking…"))
        setBusy(true)
        Task {
            defer { setBusy(false) }
            do {
                switch try await ProAccess.shared.restore() {
                case .restored:
                    say("")
                    carryOn()
                case .nothingFound:
                    say(Localized.text("No purchase found on this Apple Account."))
                case .cancelled:
                    say("")
                }
            } catch {
                say(error.localizedDescription)
            }
        }
    }
}
