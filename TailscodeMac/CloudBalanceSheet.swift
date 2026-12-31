import AppKit
import MidgarBoardUI
import MidgarCore
import TailscodeCore

/// What is left in the cloud, where it came from and what more costs. It opens from the Studio's pill and from
/// Settings, and by itself only when a picture takes more than there is, which then goes on once there is enough.
@MainActor
final class CloudBalanceSheet: CloudSheet {
    /// A picture that waits for more, and what sends it.
    struct Waiting {
        let needs: Int
        /// Has it painted in Max for nothing, where that is still to be had.
        var free: (@MainActor () -> Void)?
        /// Has the person's own computer paint it, where there is one.
        var home: CloudWayHome?
        let go: @MainActor () -> Void
    }

    private let waiting: Waiting?
    private var hasGoneOn = false
    private var offers: [CloudDesk.Offer]?
    private var salesTrouble: String?
    private var loading: Task<Void, Never>?
    private var buying: CloudPlans.Pack?
    private var lastLeft: Int?
    private var counting: CloudCountUp?
    private weak var countField: NSTextField?
    private var renderCount: (@MainActor (Int, Double) -> Void)?
    private lazy var status = Self.words("", .panelFootnote, MacTheme.Color.secondaryLabel)

    static func present(over host: NSWindow?, waiting: Waiting? = nil) {
        CloudBalanceSheet(waiting: waiting).rise(over: host)
    }

    private init(waiting: Waiting?) {
        self.waiting = waiting
        super.init(title: CloudWords.balanceTitle)
    }

    isolated deinit { counting?.stop() }

    override func fill() {
        column.spacing = MacTheme.Spacing.s
        status.isHidden = true
        foot.addArrangedSubview(status)
        let done = Self.button(Localized.text("Done")) { [weak self] in self?.cancel() }
        done.keyEquivalent = "\r"
        addButtons([done], beside: Self.links)
        for name in [CloudDesk.didChange, ProAccess.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(changed), name: name, object: nil)
        }
        write()
        CloudDesk.shared.look(force: true)
        loadOffers()
    }

    @objc private func changed() {
        write()
        goOnIfEnough()
    }

    /// The picture that waited goes by itself once it can, so nobody presses twice for it.
    private func goOnIfEnough() {
        guard let waiting, !hasGoneOn, buying == nil, let left = CloudDesk.shared.left, left >= waiting.needs
        else { return }
        hasGoneOn = true
        close(then: waiting.go)
    }

    private func loadOffers() {
        guard loading == nil else { return }
        salesTrouble = nil
        write()
        loading = Task { [weak self] in
            do {
                let offers = try await CloudDesk.shared.offers()
                self?.offers = offers
            } catch {
                self?.salesTrouble = PurchaseFailure.unreachable.errorDescription
            }
            self?.loading = nil
            self?.write()
        }
    }

    private func write() {
        renderCount = nil
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        defer { settle() }
        add(Self.headline(CloudWords.balanceTitle), gap: 14)
        guard let standing = CloudDesk.shared.told else {
            counting?.stop()
            counting = nil
            lastLeft = nil
            return add(unknown)
        }
        let left = standing.left
        if let counting, counting.to != left {
            counting.stop()
            self.counting = nil
        }
        if let waiting, standing.left < waiting.needs {
            if let free = waiting.free, standing.maxFree {
                addFreeWay(free)
            } else {
                let words = CloudRefusal(.short, left: standing.left).sentence()
                add(Self.words(words, .panelDetail, MacTheme.Color.secondaryLabel), gap: MacTheme.Spacing.m)
            }
            if let home = waiting.home { addWayHome(home) }
        }
        if let closed = standing.closed, closed.isInForce() { add(closing(closed, left: standing.left)) }
        add(balance(standing), gap: 18)
        if standing.packs { addPacks() } else { add(small(CloudWords.noPacks)) }
        if ProAccess.shared.sellsPro, !ProAccess.shared.isPro, standing.plan == nil { add(proRow) }
        add(small(CloudWords.balanceFoot), gap: MacTheme.Spacing.xs)
        if standing.packs { add(small(CloudWords.refundNote), gap: 18) }
        addAgreement(standing)
        if let before = lastLeft, left > before { climb(from: before, to: left) }
        lastLeft = left
    }

    /// The free picture, for one that was asked for at a size there is nothing left for.
    private func addFreeWay(_ go: @escaping @MainActor () -> Void) {
        add(Self.words(CloudWords.freeWaitsInMax, .panelDetail, MacTheme.Color.secondaryLabel), gap: MacTheme.Spacing.m)
        let button = Self.button(CloudWords.tryMax) { [weak self] in
            self?.hasGoneOn = true
            self?.close(then: go)
        }
        button.setAccessibilityIdentifier("cloud.free")
        add(button, gap: 18)
    }

    /// The computer instead, which is never counted.
    private func addWayHome(_ home: CloudWayHome) {
        let button = Self.button(CloudAct.onMachine.title(machine: home.machine)) { [weak self] in
            self?.hasGoneOn = true
            self?.close(then: home.go)
        }
        button.setAccessibilityIdentifier("cloud.home")
        add(button, gap: 18)
    }

    private func small(_ words: String) -> NSTextField {
        Self.words(words, .panelFootnote, MacTheme.Color.secondaryLabel)
    }

    private func quiet(
        _ title: String, color: NSColor = MacTheme.Color.accent, _ act: @escaping @MainActor () -> Void
    ) -> NSButton {
        let button = RowKit.linkButton(title) { act() }
        button.contentTintColor = color
        return button
    }

    /// Nothing is known yet: it is being asked for, or nobody answers.
    private var unknown: NSView {
        guard let trouble = CloudDesk.shared.trouble, !CloudDesk.shared.isLooking else {
            let wheel = NSProgressIndicator()
            wheel.style = .spinning
            wheel.controlSize = .small
            wheel.startAnimation(nil)
            let room = NSView()
            wheel.translatesAutoresizingMaskIntoConstraints = false
            room.translatesAutoresizingMaskIntoConstraints = false
            room.addSubview(wheel)
            NSLayoutConstraint.activate([
                room.widthAnchor.constraint(equalToConstant: Self.inside), room.heightAnchor.constraint(equalToConstant: 120),
                wheel.centerXAnchor.constraint(equalTo: room.centerXAnchor),
                wheel.centerYAnchor.constraint(equalTo: room.centerYAnchor),
            ])
            return room
        }
        let again = Self.button(FirstPictureWords.lookAgain) { [weak self] in
            CloudDesk.shared.look(force: true)
            self?.write()
        }
        return CloudCard([Self.words(trouble.title, .rowTitleStrong, width: CloudCard.inside), again], spacing: MacTheme.Spacing.m)
    }
}

/// What is left.
extension CloudBalanceSheet {
    private func balance(_ standing: CloudStanding) -> NSView {
        let whole = CloudWords.balance(standing).words
        let count = Self.words(whole, .rowTitleStrong, width: CloudCard.inside)
        count.attributedStringValue = countWords(standing, value: standing.left, share: 1)
        count.setAccessibilityLabel(whole)
        countField = count
        renderCount = { [weak self] value, share in
            guard let self, let field = self.countField else { return }
            field.attributedStringValue = self.countWords(standing, value: value, share: share)
        }
        var parts: [NSView] = [count]
        if let plan = standing.plan, plan.cap > 0 {
            let bar = FirstPictureBar()
            bar.translatesAutoresizingMaskIntoConstraints = false
            bar.show(Double(plan.left) / Double(plan.cap))
            bar.heightAnchor.constraint(equalToConstant: 6).isActive = true
            bar.widthAnchor.constraint(equalToConstant: CloudCard.inside).isActive = true
            parts.append(bar)
        }
        let lines = CloudWords.rows(standing).map(row)
        let card = CloudCard(parts + lines, spacing: 6)
        for part in parts.dropFirst() { card.rows.setCustomSpacing(10, after: part) }
        return card
    }

    /// The big number with `value` written into it: the accent at the start of a climb, settling into the
    /// label's, and the number itself in its own font.
    private func countWords(_ standing: CloudStanding, value: Int, share: Double) -> NSAttributedString {
        let (whole, number) = CloudWords.balance(standing)
        guard let spot = whole.range(of: number) else {
            return NSAttributedString(
                string: whole,
                attributes: [.font: MacTheme.Ramp.font(.rowTitleStrong), .foregroundColor: Self.tint(share)])
        }
        let shown = whole.replacingCharacters(in: spot, with: "\(value)")
        let text = NSMutableAttributedString(
            string: shown,
            attributes: [.font: MacTheme.Ramp.font(.rowTitleStrong), .foregroundColor: Self.tint(share)])
        text.addAttribute(
            .font,
            value: NSFont.monospacedDigitSystemFont(ofSize: 38 * MacTheme.UIScale.factor, weight: .bold),
            range: NSRange(
                location: whole.distance(from: whole.startIndex, to: spot.lowerBound), length: "\(value)".utf16.count))
        return text
    }

    /// The number's colour as it climbs: the accent at the start, the label's once it has arrived.
    private static func tint(_ share: Double) -> NSColor {
        guard share < 1, let from = MacTheme.Color.accent.usingColorSpace(.sRGB)?.cgColor.components,
            let to = MacTheme.Color.label.usingColorSpace(.sRGB)?.cgColor.components, from.count >= 4, to.count >= 4
        else { return MacTheme.Color.label }
        return NSColor(
            srgbRed: from[0] + (to[0] - from[0]) * CGFloat(share),
            green: from[1] + (to[1] - from[1]) * CGFloat(share),
            blue: from[2] + (to[2] - from[2]) * CGFloat(share),
            alpha: from[3] + (to[3] - from[3]) * CGFloat(share))
    }

    /// The number climbs from what was there to what is there, once, with a small swell.
    private func climb(from before: Int, to left: Int) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        counting?.stop()
        let climb = CloudCountUp(from: before, to: left, host: column) { [weak self] value, share in
            self?.renderCount?(value, share)
        }
        counting = climb
        climb.run()
        guard let countField else { return }
        countField.wantsLayer = true
        let swell = CABasicAnimation(keyPath: "transform")
        swell.fromValue = CATransform3DMakeScale(1.13, 1.13, 1)
        swell.toValue = CATransform3DIdentity
        swell.duration = 0.55
        swell.timingFunction = CAMediaTimingFunction(name: .easeOut)
        swell.preferredFrameRateRange = MidgarFrameRate.motion.range()
        countField.layer?.add(swell, forKey: "climb")
    }

    private func row(_ row: CloudWords.Row) -> NSView {
        let title = RowKit.label(row.title, font: MacTheme.Ramp.font(.panelDetail), color: MacTheme.Color.label)
        let detail = RowKit.label(
            row.detail, font: MacTheme.Ramp.font(.panelDetail), color: MacTheme.Color.secondaryLabel)
        let line = Self.stack([title, RowKit.spacer(), detail], spacing: MacTheme.Spacing.m, across: true)
        line.alignment = .firstBaseline
        line.widthAnchor.constraint(equalToConstant: CloudCard.inside).isActive = true
        for words in [title, detail] { words.setAccessibilityElement(false) }
        line.setAccessibilityElement(true)
        line.setAccessibilityRole(.staticText)
        line.setAccessibilityLabel("\(row.title), \(row.detail)")
        return line
    }

    /// Why nothing is painted now, and the way to have it looked at.
    private func closing(_ closed: CloudStanding.Closing, left: Int) -> NSView {
        let refusal = CloudRefusal(.closed, reason: closed.reason, until: closed.until)
        let mark = Self.mark(refusal.symbol, color: MacTheme.Color.warning, side: 20)
        let head = Self.stack(
            [mark, Self.words(refusal.title, .rowTitleStrong, width: CloudCard.inside - 20 - MacTheme.Spacing.s)],
            spacing: MacTheme.Spacing.s, across: true)
        var parts: [NSView] = [
            head, Self.words(refusal.sentence(left: left), .panelDetail, MacTheme.Color.secondaryLabel, width: CloudCard.inside),
        ]
        if MidgarBugBoard.model != nil {
            parts.append(Self.button(CloudAct.look.title()) { MidgarBugBoard.open(writing: CloudReport.look) })
        }
        return CloudCard(parts, spacing: MacTheme.Spacing.m)
    }

    /// Whether the person agreed, and the way to take it back.
    private func addAgreement(_ standing: CloudStanding) {
        let agreed = standing.consent > 0 && standing.hasAgreed
        add(small(CloudWords.agreedNote(agreed)), gap: MacTheme.Spacing.xs)
        guard agreed else { return }
        add(quiet(CloudWords.takeBack, color: MacTheme.Color.danger) { [weak self] in self?.askToTakeBack() })
    }

    private func askToTakeBack() {
        MacDialogs.confirm(
            on: window, title: CloudWords.takeBack, body: CloudWords.takeBackNote, confirmLabel: CloudWords.takeBack
        ) { [weak self] in
            Task {
                do { try await CloudDesk.shared.takeBackConsent() } catch {
                    self?.say((error as? CloudRefusal ?? CloudRefusal(.silent)).title)
                }
            }
        }
    }
}

/// More of them.
extension CloudBalanceSheet {
    private func addPacks() {
        if let salesTrouble {
            return add(
                CloudCard([
                    Self.words(salesTrouble, .panelDetail, MacTheme.Color.secondaryLabel, width: CloudCard.inside),
                    quiet(FirstPictureWords.lookAgain) { [weak self] in self?.loadOffers() },
                ]))
        }
        if let offers, offers.isEmpty { return add(small(CloudWords.noPacks)) }
        let heading = small(CloudWords.needMore)
        heading.setAccessibilitySubrole(.init(rawValue: "AXHeading"))
        add(heading)
        let rows = offers.map { $0.map { packRow($0.pack, offer: $0) } }
            ?? CloudPlans.Pack.allCases.map { packRow($0, offer: nil) }
        add(CloudCard(rows, spacing: 10), gap: MacTheme.Spacing.m)
    }

    private func packRow(_ pack: CloudPlans.Pack, offer: CloudDesk.Offer?) -> NSView {
        let title = RowKit.label(
            CloudWords.pack(pack.pictures), font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        let each = RowKit.label(
            offer.map { CloudWords.each($0.each, of: pack) } ?? " ", font: MacTheme.Ramp.font(.panelFootnote),
            color: MacTheme.Color.secondaryLabel)
        for words in [title, each] { words.setAccessibilityElement(false) }
        let price = Self.button(offer?.price ?? "…") { [weak self] in self?.buy(pack) }
        price.isEnabled = offer != nil && buying == nil
        price.setAccessibilityLabel(CloudWords.pack(pack.pictures))
        price.setAccessibilityHelp(offer.map { "\($0.price), \(CloudWords.each($0.each, of: pack))" })
        price.setAccessibilityIdentifier("cloud.pack.\(pack.pictures)")
        price.widthAnchor.constraint(greaterThanOrEqualToConstant: 84).isActive = true
        var parts: [NSView] = [Self.stack([title, each], spacing: 1), RowKit.spacer()]
        if buying == pack {
            let wheel = NSProgressIndicator()
            wheel.style = .spinning
            wheel.controlSize = .small
            wheel.startAnimation(nil)
            parts.append(wheel)
        }
        let row = Self.stack(parts + [price], spacing: MacTheme.Spacing.s, across: true)
        row.widthAnchor.constraint(equalToConstant: CloudCard.inside).isActive = true
        return row
    }

    private func buy(_ pack: CloudPlans.Pack) {
        guard buying == nil else { return }
        buying = pack
        isHeld = true
        say(nil)
        write()
        Task { [weak self] in
            do {
                let outcome = try await CloudDesk.shared.buy(pack, in: self?.window)
                self?.settle(outcome)
            } catch {
                self?.settle(error)
            }
        }
    }

    private func settle(_ outcome: CloudDesk.Purchase) {
        buying = nil
        isHeld = false
        switch outcome {
        case .added(let count): say(CloudWords.added(count))
        case .coming(let count): say(CloudWords.coming(count))
        case .awaitingApproval: say(CloudWords.awaitingApproval)
        case .cancelled: break
        }
        changed()
    }

    private func settle(_ error: any Error) {
        buying = nil
        isHeld = false
        say(error.localizedDescription)
        write()
    }

    private func say(_ words: String?) {
        status.stringValue = words ?? ""
        status.isHidden = words == nil
        settle()
        guard let words else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [.announcement: words])
    }

    /// The other way to more, for somebody without Pro.
    private var proRow: NSView {
        let more = quiet(CloudWords.proIncludes) { [weak self] in
            self?.close { ProWindowController().present(placement: .feature) }
        }
        more.image = StudioTheme.symbol("chevron.forward", size: 10 * MacTheme.UIScale.factor, weight: .semibold)
        more.imagePosition = .imageTrailing
        return more
    }
}
