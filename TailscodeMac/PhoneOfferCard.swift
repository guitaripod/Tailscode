import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarStage
import TailscodeCore

/// The sidebar's card for the phone app (`PhoneOffer`): a dark stage where a hand of phones shows
/// what the phone does while nobody sits at this Mac, the caption of the phone in front, and one
/// button that turns the card round to the App Store listing as a code the phone's camera reads.
///
/// The stage moves while the pointer is over the card, for two turns of the hand when the card
/// first shows and for one turn whenever the window comes forward; the rest of the time it holds
/// its last frame and draws nothing, because the sidebar is on screen all day.
@MainActor
final class PhoneOfferCard: NSView {
    /// Whether another card in the footer is showing, which this one yields to.
    var otherCardShown: () -> Bool = { false }
    /// How tall the sidebar the card stands in is.
    var sidebarHeight: () -> CGFloat = { .greatestFiniteMagnitude }
    /// Whether this Mac has saved a machine of the person's own, the demo world's left out.
    var ownsMachine: () -> Bool = {
        ServerDirectory.shared.savedProfiles.contains { !$0.id.hasPrefix(DemoWorld.profilePrefix) }
    }
    /// Whether a hide still holds the card back.
    var resting: () -> Bool = { PhoneOffer.isResting(release: PhoneOfferCard.release) }
    /// Whether the person's machines heard from a phone running the app lately.
    var carriesPhone: () -> Bool = { PhoneOffer.carriesPhone() }
    /// Whether this process has asked the machines for phones yet.
    var looked: () -> Bool = { PhoneOffer.hasLooked }
    /// The machines asked for phones: each of the person's own, with the backend that reaches it.
    var machines: () -> [(id: String, backend: any CodingAgentBackend)] = {
        ServerDirectory.shared.savedProfiles.compactMap { profile in
            guard !profile.id.hasPrefix(DemoWorld.profilePrefix),
                let backend = ServerDirectory.shared.backend(for: profile)
            else { return nil }
            return (profile.id, backend)
        }
    }

    /// This copy's release, which a hide rests through.
    static var release: String { BetaEnvironment.appVersion.release }

    private(set) var showsCode = false
    private(set) var front: PhoneOffer.Stop = .approve

    private let appearanceOnCard = NSAppearance(named: .darkAqua) ?? NSAppearance.currentDrawing()
    private var inks: PhoneStage.Inks
    let hero: MidgarHeroView
    private let stage = NSView()
    private let face = NSView()
    private let codeFace = NSView()
    private let caption = NSTextField(wrappingLabelWithString: "")
    private let captionSizer = NSTextField(wrappingLabelWithString: "")
    private let byline = NSTextField(wrappingLabelWithString: "")
    private let getButton = CardPill(prominent: true)
    private let plate = NSView()
    private let code = NSImageView()
    private let scan = NSTextField(wrappingLabelWithString: "")
    private let price = NSTextField(labelWithString: "")
    private let copyButton = CardPill(prominent: false)
    private let doneButton = CardPill(prominent: false)
    private let closeButton = NSButton()
    private var hanging: Task<Void, Never>?
    private var holding: Task<Void, Never>?
    private var copied: Task<Void, Never>?
    private var hovered = false
    private var frontMovedAt = ContinuousClock.now
    private var keyWatch: NSObjectProtocol?
    private var hasShown = false
    private var faceTrailing: [NSLayoutConstraint] = []
    private var codeDrawnAt: CGFloat = 0

    static let stageHeight: CGFloat = 132
    private static let inset: CGFloat = 14
    private static let codeSide: CGFloat = 124
    private static let platePadding: CGFloat = 8
    private static let pillHeight: CGFloat = 28
    private static let arrival: Duration = .seconds(PhoneFan.cycle * 2 + PhoneFan.move)
    private static let comeForward: Duration = .seconds(PhoneFan.move + 0.4)
    private static let settle: Duration = .seconds(PhoneFan.move + 0.1)

    init() {
        inks = PhoneStage.Inks(appearanceOnCard)
        hero = MidgarHeroView(label: "Phone card", look: PhoneStage.look(inks))
        super.init(frame: .zero)
        appearance = appearanceOnCard
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.card
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(PhoneOffer.title)

        hero.isOutOfSight = true
        hero.onFront = { [weak self] id in self?.fronted(id) }
        stage.translatesAutoresizingMaskIntoConstraints = false
        hero.frame = stage.bounds
        hero.autoresizingMask = [.width, .height]
        stage.addSubview(hero)
        stage.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(showCode)))
        addSubview(stage)

        buildFace()
        buildCodeFace()
        buildClose()
        menu = makeMenu()

        let watched: [Notification.Name] = [
            PhoneOffer.didChange, ServerDirectory.didChange, ProAccess.didChange, ProInvitation.didChange,
            ProNotice.didChange,
        ]
        for name in watched {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshSoon), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(applyTheme), name: MacTheme.Chrome.didRepaint, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(lookForPhones), name: ServerDirectory.didChange, object: nil)
        applyTheme()
        refresh()
        DispatchQueue.main.async { [weak self] in self?.lookForPhones() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Shows the card when `PhoneOffer` says it is due and hides it otherwise.
    func refresh() {
        let shown = PhoneOffer.isShown(
            resting: resting(), carriesPhone: carriesPhone(), looked: looked(), ownsMachine: ownsMachine(),
            anotherCardShown: otherCardShown(), sidebarHeight: Double(sidebarHeight()))
        byline.stringValue = PhoneOffer.byline(ownsPro: Self.ownsPro)
        price.stringValue = PhoneOffer.price(ownsPro: Self.ownsPro)
        guard shown == isHidden else { return }
        isHidden = !shown
        faceTrailing.forEach { $0.isActive = shown }
        if shown {
            arrive()
        } else {
            hold(after: nil)
            if showsCode { turn(toCode: false, animated: false) }
        }
    }

    /// Whether this Mac's Apple Account owns Pro, which the phone, as the same purchase, takes
    /// along. The direct build is unlocked without owning anything, so it never says so.
    private static var ownsPro: Bool {
        ProAccess.shared.sellsPro && ProAccess.shared.isPro
    }

    /// Turns the card round to the code, as its button and the menu's own door do.
    @objc func showCode() {
        turn(toCode: true, animated: true)
    }

    @objc func showStage() {
        turn(toCode: false, animated: true)
    }

    @objc private func hideCard() {
        PhoneOffer.hide(release: Self.release)
    }

    /// Asks the machines whether a phone of the person's carries the app, which keeps the card
    /// away for good; Core keeps it to a change of machines or once an hour.
    @objc private func lookForPhones() {
        let machines = machines()
        Task.detached { await PhoneOffer.lookForPhones(on: machines) }
    }

    @objc private func copyLink() {
        RowKit.copyToClipboard(PhoneOffer.listing)
        copyButton.label = Localized.text("Copied")
        copied?.cancel()
        copied = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.copyButton.label = Localized.text("Copy Link")
        }
    }

    @objc private func refreshSoon() {
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    private func buildFace() {
        face.translatesAutoresizingMaskIntoConstraints = false
        addSubview(face)
        captionSizer.alphaValue = 0
        captionSizer.setAccessibilityElement(false)
        for label in [captionSizer, caption] {
            label.isSelectable = false
            label.maximumNumberOfLines = 3
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            face.addSubview(label)
        }
        byline.isSelectable = false
        byline.maximumNumberOfLines = 2
        byline.translatesAutoresizingMaskIntoConstraints = false
        byline.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        face.addSubview(byline)
        getButton.label = PhoneOffer.action
        getButton.target = self
        getButton.action = #selector(showCode)
        face.addSubview(getButton)

        let inset = Self.inset
        let trailing = [
            captionSizer.trailingAnchor.constraint(equalTo: face.trailingAnchor, constant: -inset),
            byline.trailingAnchor.constraint(equalTo: face.trailingAnchor, constant: -inset),
            getButton.trailingAnchor.constraint(equalTo: face.trailingAnchor, constant: -inset),
        ]
        faceTrailing = trailing
        NSLayoutConstraint.activate(
            trailing + [
                stage.topAnchor.constraint(equalTo: topAnchor),
                stage.leadingAnchor.constraint(equalTo: leadingAnchor),
                stage.trailingAnchor.constraint(equalTo: trailingAnchor),
                stage.heightAnchor.constraint(equalToConstant: Self.stageHeight),
                face.topAnchor.constraint(equalTo: stage.bottomAnchor),
                face.leadingAnchor.constraint(equalTo: leadingAnchor),
                face.trailingAnchor.constraint(equalTo: trailingAnchor),
                face.bottomAnchor.constraint(equalTo: bottomAnchor),
                captionSizer.topAnchor.constraint(equalTo: face.topAnchor, constant: 2),
                captionSizer.leadingAnchor.constraint(equalTo: face.leadingAnchor, constant: inset),
                caption.topAnchor.constraint(equalTo: captionSizer.topAnchor),
                caption.leadingAnchor.constraint(equalTo: captionSizer.leadingAnchor),
                caption.trailingAnchor.constraint(equalTo: captionSizer.trailingAnchor),
                byline.topAnchor.constraint(equalTo: captionSizer.bottomAnchor, constant: 4),
                byline.leadingAnchor.constraint(equalTo: face.leadingAnchor, constant: inset),
                getButton.topAnchor.constraint(equalTo: byline.bottomAnchor, constant: 12),
                getButton.leadingAnchor.constraint(equalTo: face.leadingAnchor, constant: inset),
                getButton.heightAnchor.constraint(equalToConstant: Self.pillHeight),
                getButton.bottomAnchor.constraint(equalTo: face.bottomAnchor, constant: -inset),
            ])
        show(stop: front, animated: false)
    }

    private func buildCodeFace() {
        codeFace.translatesAutoresizingMaskIntoConstraints = false
        codeFace.isHidden = true
        codeFace.alphaValue = 0
        addSubview(codeFace)

        plate.wantsLayer = true
        plate.layer?.backgroundColor = NSColor.white.cgColor
        plate.layer?.cornerRadius = 12
        plate.layer?.cornerCurve = .continuous
        plate.translatesAutoresizingMaskIntoConstraints = false
        plate.setAccessibilityElement(true)
        plate.setAccessibilityRole(.image)
        plate.setAccessibilityLabel(PhoneOffer.codeLabel)
        code.imageScaling = .scaleProportionallyUpOrDown
        code.translatesAutoresizingMaskIntoConstraints = false
        code.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(codeResized), name: NSView.frameDidChangeNotification, object: code)
        plate.addSubview(code)

        scan.stringValue = PhoneOffer.scan
        scan.alignment = .center
        scan.isSelectable = false
        scan.maximumNumberOfLines = 2
        price.alignment = .center
        price.lineBreakMode = .byTruncatingTail
        copyButton.label = Localized.text("Copy Link")
        copyButton.target = self
        copyButton.action = #selector(copyLink)
        doneButton.label = Localized.text("Done")
        doneButton.target = self
        doneButton.action = #selector(showStage)
        let buttons = NSStackView(views: [copyButton, doneButton])
        buttons.orientation = .horizontal
        buttons.distribution = .fillEqually
        buttons.spacing = MacTheme.Spacing.s
        let column = NSLayoutGuide()
        codeFace.addLayoutGuide(column)
        for view in [plate, scan, price, buttons] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            codeFace.addSubview(view)
        }
        for label in [scan, price] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.setContentCompressionResistancePriority(.init(900), for: .vertical)
        }
        for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            code.setContentCompressionResistancePriority(.fittingSizeCompression, for: axis)
            code.setContentHuggingPriority(.fittingSizeCompression, for: axis)
        }
        let largest = Self.codeSide + 2 * Self.platePadding
        let roomy = plate.heightAnchor.constraint(equalToConstant: largest)
        roomy.priority = .defaultLow
        let inset = Self.inset
        NSLayoutConstraint.activate([
            codeFace.topAnchor.constraint(equalTo: topAnchor),
            codeFace.leadingAnchor.constraint(equalTo: leadingAnchor),
            codeFace.trailingAnchor.constraint(equalTo: trailingAnchor),
            codeFace.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.centerYAnchor.constraint(equalTo: codeFace.centerYAnchor),
            column.topAnchor.constraint(greaterThanOrEqualTo: codeFace.topAnchor, constant: inset),
            column.bottomAnchor.constraint(lessThanOrEqualTo: codeFace.bottomAnchor, constant: -inset),
            column.leadingAnchor.constraint(equalTo: codeFace.leadingAnchor, constant: inset),
            column.trailingAnchor.constraint(equalTo: codeFace.trailingAnchor, constant: -inset),
            plate.topAnchor.constraint(equalTo: column.topAnchor),
            plate.centerXAnchor.constraint(equalTo: column.centerXAnchor),
            plate.heightAnchor.constraint(lessThanOrEqualToConstant: largest),
            roomy,
            plate.widthAnchor.constraint(equalTo: plate.heightAnchor),
            scan.topAnchor.constraint(equalTo: plate.bottomAnchor, constant: MacTheme.Spacing.s + 2),
            price.topAnchor.constraint(equalTo: scan.bottomAnchor, constant: MacTheme.Spacing.xs),
            buttons.topAnchor.constraint(equalTo: price.bottomAnchor, constant: MacTheme.Spacing.m),
            buttons.bottomAnchor.constraint(equalTo: column.bottomAnchor),
            buttons.heightAnchor.constraint(equalToConstant: Self.pillHeight),
            code.centerXAnchor.constraint(equalTo: plate.centerXAnchor),
            code.centerYAnchor.constraint(equalTo: plate.centerYAnchor),
            code.widthAnchor.constraint(equalTo: plate.widthAnchor, constant: -2 * Self.platePadding),
            code.heightAnchor.constraint(equalTo: code.widthAnchor),
        ] + [scan, price, buttons].flatMap { view in
            [
                view.leadingAnchor.constraint(equalTo: column.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            ]
        })
    }

    private func buildClose() {
        closeButton.image = NSImage(
            systemSymbolName: "xmark.circle.fill", accessibilityDescription: PhoneOffer.hideAction)
        closeButton.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        closeButton.isBordered = false
        closeButton.imagePosition = .imageOnly
        closeButton.toolTip = PhoneOffer.hideAction
        closeButton.target = self
        closeButton.action = #selector(hideCard)
        closeButton.alphaValue = 0
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(closeButton)
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
        ])
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        let item = NSMenuItem(title: PhoneOffer.hideAction, action: #selector(hideCard), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return menu
    }

    @objc private func applyTheme() {
        var resolved: (ground: CGColor, rim: CGColor, caption: NSColor)?
        appearanceOnCard.performAsCurrentDrawingAppearance {
            let next = PhoneStage.Inks(appearanceOnCard)
            if next != inks || hanging == nil {
                inks = next
                hero.look = PhoneStage.look(next)
                hang()
            }
            resolved = (
                ProStage.color(inks.ground), NSColor.white.withAlphaComponent(0.1).cgColor,
                Self.lifted(MacTheme.Color.accent)
            )
        }
        guard let resolved else { return }
        layer?.backgroundColor = resolved.ground
        layer?.borderColor = resolved.rim
        let captionFont = MacTheme.Ramp.font(.cardTitle)
        for label in [captionSizer, caption] { label.font = captionFont }
        caption.textColor = resolved.caption
        byline.font = MacTheme.Ramp.font(.panelFootnote)
        byline.textColor = NSColor.white.withAlphaComponent(0.6)
        scan.font = captionFont
        scan.textColor = NSColor.white.withAlphaComponent(0.92)
        price.font = MacTheme.Ramp.font(.panelFootnote)
        price.textColor = NSColor.white.withAlphaComponent(0.6)
        closeButton.contentTintColor = NSColor.white.withAlphaComponent(0.55)
        let accent = MidgarHeroColor(MacTheme.Color.accent, in: appearanceOnCard)
        let onAccent = PhoneStage.Inks.readable(on: accent)
        getButton.paint(
            fill: NSColor(srgbRed: accent.red, green: accent.green, blue: accent.blue, alpha: 1),
            ink: NSColor(srgbRed: onAccent.red, green: onAccent.green, blue: onAccent.blue, alpha: 1))
        for pill in [copyButton, doneButton] {
            pill.paint(fill: NSColor.white.withAlphaComponent(0.14), ink: .white)
        }
        captionSizer.stringValue = PhoneOffer.longestCaption
        drawCode()
    }

    @objc private func codeResized() {
        guard code.bounds.width > 0, abs(code.bounds.width - codeDrawnAt) > 0.5 else { return }
        drawCode()
    }

    /// Draws the code at the size it stands at, whole pixels to a module, so the phone's camera
    /// reads sharp edges however far a short card shrinks it.
    private func drawCode() {
        let side = code.bounds.width > 0 ? code.bounds.width : Self.codeSide
        code.image = MacStoreDoors.listingCode(side: side, scale: window?.backingScaleFactor ?? 2)
        codeDrawnAt = side
    }

    /// The accent brightened toward white, so even a deep accent reads on the dark card.
    private static func lifted(_ color: NSColor) -> NSColor {
        guard let srgb = color.usingColorSpace(.sRGB) else { return .white }
        let lift: CGFloat = 0.45
        return NSColor(
            srgbRed: srgb.redComponent + (1 - srgb.redComponent) * lift,
            green: srgb.greenComponent + (1 - srgb.greenComponent) * lift,
            blue: srgb.blueComponent + (1 - srgb.blueComponent) * lift, alpha: 1)
    }

    private func hang() {
        let inks = inks
        hanging?.cancel()
        hanging = Task { [weak self] in
            let cards = await PhoneStage.cards(inks)
            guard !Task.isCancelled, let self else { return }
            hero.show(cards)
        }
    }

    private func fronted(_ id: String) {
        guard let stop = PhoneStage.stop(of: id) else { return }
        frontMovedAt = .now
        show(stop: stop, animated: true)
    }

    /// Puts `stop`'s caption on the line, the old one fading out before the new one comes in.
    private func show(stop: PhoneOffer.Stop, animated: Bool) {
        guard stop != front || caption.stringValue.isEmpty else { return }
        front = stop
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            caption.stringValue = stop.caption
            caption.alphaValue = 1
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            caption.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.front == stop else { return }
                self.caption.stringValue = stop.caption
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.22
                    self.caption.animator().alphaValue = 1
                }
            }
        }
    }

    private func turn(toCode: Bool, animated: Bool) {
        guard toCode != showsCode else { return }
        showsCode = toCode
        let incoming = toCode ? codeFace : face
        let outgoing = toCode ? face : codeFace
        incoming.isHidden = false
        if toCode {
            hold(after: nil)
            window?.makeFirstResponder(nil)
        } else {
            wake(for: Self.comeForward)
        }
        guard animated else {
            incoming.alphaValue = 1
            outgoing.alphaValue = 0
            hero.alphaValue = toCode ? 0.35 : 1
            settleTurn(toCode)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            incoming.animator().alphaValue = 1
            outgoing.animator().alphaValue = 0
            hero.animator().alphaValue = toCode ? 0.35 : 1
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.settleTurn(toCode) }
        }
    }

    /// Takes the face the card turned away from out of the way of the pointer and VoiceOver.
    private func settleTurn(_ toCode: Bool) {
        guard showsCode == toCode else { return }
        (toCode ? face : codeFace).isHidden = true
    }

    private func arrive() {
        if !hasShown {
            hasShown = true
            wake(for: Self.arrival)
        } else {
            wake(for: Self.comeForward)
        }
    }

    /// Lets the stage move, for `duration` or, with none, until the pointer leaves.
    private func wake(for duration: Duration?) {
        guard !isHidden, !showsCode, window != nil else { return }
        resumeStage()
        hold(after: duration)
    }

    /// Holds the stage's frame after `duration`, or at once with none, never while the pointer is
    /// over the card, and never halfway between two phones.
    private func hold(after duration: Duration?) {
        holding?.cancel()
        guard let duration else {
            hero.isOutOfSight = true
            return
        }
        holding = Task { [weak self] in
            try? await Task.sleep(for: duration)
            while let self, !Task.isCancelled {
                let since = ContinuousClock.now - self.frontMovedAt
                guard since < Self.settle else { break }
                try? await Task.sleep(for: Self.settle - since)
            }
            guard !Task.isCancelled, let self, !self.hovered else { return }
            self.hero.isOutOfSight = true
        }
    }

    /// Wakes the stage where it was held. Its clock runs on while it is held, so waking it as it
    /// is would jump the hand to wherever it would be by now; a stage put back into its window
    /// starts a clock of its own, which the hero carries on from the frame it drew last.
    private func resumeStage() {
        guard hero.isOutOfSight else { return }
        hero.removeFromSuperview()
        hero.frame = stage.bounds
        stage.addSubview(hero, positioned: .below, relativeTo: nil)
        hero.isOutOfSight = false
    }

    override func layout() {
        super.layout()
        let below = bounds.height - Self.stageHeight
        let bleed = NSEdgeInsets(top: 0, left: 0, bottom: max(below, 0), right: 0)
        if !NSEdgeInsetsEqual(hero.bleed, bleed) { hero.bleed = bleed }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyWatch { NotificationCenter.default.removeObserver(keyWatch) }
        keyWatch = nil
        guard let window else { return }
        keyWatch = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cameForward() }
        }
        applyTheme()
        if !isHidden { arrive() }
    }

    private func cameForward() {
        lookForPhones()
        guard !isHidden, !showsCode, hero.isOutOfSight else { return }
        resumeStage()
        hero.advance()
        hold(after: Self.comeForward)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        closeButton.animator().alphaValue = 1
        wake(for: nil)
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        closeButton.animator().alphaValue = 0
        if !showsCode { hold(after: Self.settle) }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        drawCode()
    }

    override func accessibilityPerformPress() -> Bool {
        showCode()
        return true
    }
}

/// What the self-test reads and does to a card that never reaches a screen, where an animation
/// that ends later would leave it reading the card halfway round.
extension PhoneOfferCard {
    var sellingControls: [NSView] { [caption, byline, getButton, closeButton] }

    var codeControls: [NSView] { [plate, scan, price, copyButton, doneButton] }

    /// Whether the code face's words stand whole: the line that says to scan and the price.
    var codeWordsFit: Bool {
        [scan, price].allSatisfy { label in
            guard let cell = label.cell else { return false }
            let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: label.bounds.width, height: 10_000))
            return label.bounds.height > 1 && needed.height <= label.bounds.height + 0.5
                && label.attributedStringValue.size().width <= label.bounds.width * CGFloat(label.maximumNumberOfLines == 1 ? 1 : 2) + 0.5
        }
    }

    var codeSide: CGFloat { codeDrawnAt }

    func pressHide() {
        hideCard()
    }

    var captionFits: Bool {
        guard let cell = caption.cell else { return false }
        let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: caption.bounds.width, height: 10_000))
        return needed.height <= caption.bounds.height + 0.5 && caption.stringValue == front.caption
    }

    var codeIsShown: Bool { !codeFace.isHidden && face.isHidden }

    var hasCode: Bool { code.image != nil }

    func pose(_ stop: PhoneOffer.Stop) {
        show(stop: stop, animated: false)
    }

    func finishTurning() {
        face.alphaValue = showsCode ? 0 : 1
        codeFace.alphaValue = showsCode ? 1 : 0
        hero.alphaValue = showsCode ? 0.35 : 1
        settleTurn(showsCode)
    }
}

/// A capsule button on the dark card: the accent for the one that sells, a veil of white for the
/// others.
@MainActor
private final class CardPill: NSButton {
    private let prominent: Bool
    private var fill = NSColor.white
    private var ink = NSColor.black
    private var isInside = false

    init(prominent: Bool) {
        self.prominent = prominent
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerCurve = .continuous
        translatesAutoresizingMaskIntoConstraints = false
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        setButtonType(.momentaryChange)
        (cell as? NSButtonCell)?.lineBreakMode = .byTruncatingTail
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var label = "" {
        didSet { dress() }
    }

    override var isHighlighted: Bool {
        didSet { dress() }
    }

    func paint(fill: NSColor, ink: NSColor) {
        self.fill = fill
        self.ink = ink
        dress()
    }

    private func dress() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        attributedTitle = NSAttributedString(
            string: label,
            attributes: [
                .font: MacTheme.Ramp.font(prominent ? .cardTitle : .control), .foregroundColor: ink,
                .paragraphStyle: paragraph,
            ])
        let lift: CGFloat = isHighlighted ? -0.12 : (isInside ? 0.08 : 0)
        let shown = lift >= 0 ? fill.blended(withFraction: lift, of: .white) : fill.blended(withFraction: -lift, of: .black)
        layer?.backgroundColor = (shown ?? fill).cgColor
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    override var intrinsicContentSize: NSSize {
        let size = attributedTitle.size()
        return NSSize(width: ceil(size.width) + 28, height: NSView.noIntrinsicMetric)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        isInside = true
        dress()
    }

    override func mouseExited(with event: NSEvent) {
        isInside = false
        dress()
    }
}
