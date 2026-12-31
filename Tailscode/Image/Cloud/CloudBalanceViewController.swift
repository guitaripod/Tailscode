import MidgarBoardUI
import TailscodeCore
import UIKit

/// What is left in the cloud, where it came from and what more costs. It opens from the Studio's bar and from
/// Settings, and by itself only when a picture takes more than there is, which then goes on once there is enough.
@MainActor
final class CloudBalanceViewController: CloudPageViewController {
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
    private var countLabel: UILabel?
    private var renderCount: (@MainActor (Int) -> Void)?

    private let body = UIStackView()
    private lazy var status = label(nil, .panelFootnote, Theme.Color.secondaryLabel)

    init(waiting: Waiting? = nil) {
        self.waiting = waiting
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    isolated deinit { counting?.stop() }

    static func present(over presenter: UIViewController, waiting: Waiting? = nil) {
        CloudBalanceViewController(waiting: waiting).rise(over: presenter)
    }

    override func fill() {
        head(CloudWords.balanceTitle)
        body.axis = .vertical
        body.spacing = Theme.Spacing.s
        column.addArrangedSubview(body)
        status.textAlignment = .center
        status.isHidden = true
        foot.addArrangedSubview(status)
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
        dismiss(animated: true) { waiting.go() }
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
        body.arrangedSubviews.forEach { $0.removeFromSuperview() }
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
                add(freeWay(free), gap: 20)
            } else {
                let words = CloudRefusal(.short, left: standing.left).sentence()
                add(label(words, .panelDetail, Theme.Color.secondaryLabel), gap: Theme.Spacing.m)
            }
            if let home = waiting.home { add(wayHome(home), gap: 20) }
        }
        if let closed = standing.closed, closed.isInForce() { add(closing(closed, left: standing.left)) }
        add(balance(standing), gap: 20)
        if standing.packs { addPacks() } else { add(small(CloudWords.noPacks)) }
        if ProAccess.shared.sellsPro, !ProAccess.shared.isPro, standing.plan == nil { add(proRow) }
        add(small(CloudWords.balanceFoot), gap: Theme.Spacing.s)
        if standing.packs { add(small(CloudWords.refundNote)) }
        add(agreement(standing), before: 20)
        if let before = lastLeft, left > before { climb(from: before, to: left) }
        lastLeft = left
        setNeedsHeight()
    }

    /// The free picture, for one that was asked for at a size there is nothing left for.
    private func freeWay(_ go: @escaping @MainActor () -> Void) -> UIView {
        let button = PrimaryButton(title: CloudWords.tryMax)
        button.accessibilityIdentifier = "cloud.free"
        button.addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.tap()
                self?.hasGoneOn = true
                self?.dismiss(animated: true, completion: go)
            }, for: .touchUpInside)
        let group = UIStackView(
            arrangedSubviews: [label(CloudWords.freeWaitsInMax, .panelDetail, Theme.Color.secondaryLabel), button])
        group.axis = .vertical
        group.spacing = Theme.Spacing.m
        return group
    }

    /// The computer instead, which is never counted.
    private func wayHome(_ home: CloudWayHome) -> UIView {
        let button = SecondaryButton(title: CloudAct.onMachine.title(machine: home.machine))
        button.accessibilityIdentifier = "cloud.home"
        button.addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.tap()
                self?.hasGoneOn = true
                self?.dismiss(animated: true, completion: home.go)
            }, for: .touchUpInside)
        return button
    }

    private func setNeedsHeight() { view.setNeedsLayout() }

    private func add(_ part: UIView, gap: CGFloat? = nil, before: CGFloat? = nil) {
        if let before, let last = body.arrangedSubviews.last { body.setCustomSpacing(before, after: last) }
        body.addArrangedSubview(part)
        if let gap { body.setCustomSpacing(gap, after: part) }
    }

    private func small(_ words: String) -> UILabel { label(words, .panelFootnote, Theme.Color.secondaryLabel) }

    /// Nothing is known yet: it is being asked for, or nobody answers.
    private var unknown: UIView {
        guard let trouble = CloudDesk.shared.trouble, !CloudDesk.shared.isLooking else {
            let wheel = UIActivityIndicatorView(style: .medium)
            wheel.startAnimating()
            wheel.heightAnchor.constraint(equalToConstant: 120).isActive = true
            return wheel
        }
        let again = SecondaryButton(title: FirstPictureWords.lookAgain)
        again.addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.tap()
                CloudDesk.shared.look(force: true)
                self?.write()
            }, for: .touchUpInside)
        return card([label(trouble.title, .rowTitleStrong), again], spacing: Theme.Spacing.m)
    }
}

/// What is left.
extension CloudBalanceViewController {
    private func balance(_ standing: CloudStanding) -> UIView {
        let count = label(nil, .rowTitleStrong)
        count.attributedText = countWords(standing, value: standing.left)
        count.accessibilityLabel = CloudWords.balance(standing).words
        countLabel = count
        renderCount = { [weak self] value in
            guard let self else { return }
            self.countLabel?.attributedText = self.countWords(standing, value: value)
        }

        var parts: [UIView] = [count]
        if let plan = standing.plan, plan.cap > 0 {
            let bar = UIProgressView(progressViewStyle: .bar)
            bar.progress = Float(plan.left) / Float(plan.cap)
            bar.progressTintColor = Theme.Color.accent
            bar.trackTintColor = Theme.Color.label.withAlphaComponent(0.12)
            bar.layer.cornerRadius = 3
            bar.clipsToBounds = true
            bar.heightAnchor.constraint(equalToConstant: 6).isActive = true
            bar.isAccessibilityElement = false
            parts.append(bar)
        }
        parts += CloudWords.rows(standing).map(row)
        let card = card(parts, spacing: 6)
        card.setCustomSpacing(standing.plan == nil ? 2 : 10, after: count)
        if parts.count > 1, standing.plan != nil { card.setCustomSpacing(10, after: parts[1]) }
        return card
    }

    /// The big number with `value` written into it, the number in its own font.
    private func countWords(_ standing: CloudStanding, value: Int) -> NSAttributedString {
        let (whole, number) = CloudWords.balance(standing)
        guard let spot = whole.range(of: number) else {
            return NSAttributedString(
                string: whole,
                attributes: [.font: Theme.Ramp.font(.rowTitleStrong), .foregroundColor: Theme.Color.label])
        }
        let shown = whole.replacingCharacters(in: spot, with: "\(value)")
        let words = NSMutableAttributedString(
            string: shown,
            attributes: [.font: Theme.Ramp.font(.rowTitleStrong), .foregroundColor: Theme.Color.label])
        let large = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 42, weight: .bold), maximumPointSize: 72)
        words.addAttribute(
            .font, value: large,
            range: NSRange(
                location: whole.distance(from: whole.startIndex, to: spot.lowerBound), length: "\(value)".utf16.count))
        return words
    }

    /// The number climbs from what was there to what is there, once, with a small swell.
    private func climb(from before: Int, to left: Int) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        counting?.stop()
        let climb = CloudCountUp(from: before, to: left) { [weak self] value, _ in
            self?.renderCount?(value)
        }
        counting = climb
        climb.run()
        guard let countLabel else { return }
        countLabel.transform = CGAffineTransform(scaleX: 1, y: 1)
        UIView.animateKeyframes(
            withDuration: 0.62, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.28) {
                countLabel.transform = CGAffineTransform(scaleX: 1.13, y: 1.13)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.28, relativeDuration: 0.72) {
                countLabel.transform = .identity
            }
        }
    }

    private func row(_ row: CloudWords.Row) -> UIView {
        let title = label(row.title, .panelDetail)
        let detail = label(row.detail, .panelDetail, Theme.Color.secondaryLabel)
        detail.textAlignment = .natural
        detail.setContentHuggingPriority(.required, for: .horizontal)
        let line = UIStackView(arrangedSubviews: [title, detail])
        let isTall = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        line.axis = isTall ? .vertical : .horizontal
        line.spacing = isTall ? 0 : Theme.Spacing.m
        line.alignment = isTall ? .leading : .firstBaseline
        line.isAccessibilityElement = true
        line.accessibilityLabel = "\(row.title), \(row.detail)"
        return line
    }

    /// Why nothing is painted now, and the way to have it looked at.
    private func closing(_ closed: CloudStanding.Closing, left: Int) -> UIView {
        let refusal = CloudRefusal(.closed, reason: closed.reason, until: closed.until)
        let head = UIStackView(arrangedSubviews: [mark(refusal.symbol, .rowTitleStrong), label(refusal.title, .rowTitleStrong)])
        head.spacing = Theme.Spacing.s
        (head.arrangedSubviews.first as? UIImageView)?.tintColor = Theme.Color.warning
        var parts: [UIView] = [head, label(refusal.sentence(left: left), .panelDetail, Theme.Color.secondaryLabel)]
        if MidgarBugBoard.model != nil {
            let look = SecondaryButton(title: CloudAct.look.title())
            look.addAction(
                UIAction { [weak self] _ in
                    Theme.Haptics.tap()
                    MidgarBugBoard.open(from: self, writing: CloudReport.look)
                }, for: .touchUpInside)
            parts.append(look)
        }
        return card(parts, spacing: Theme.Spacing.m)
    }

    /// Whether the person agreed, and the way to take it back.
    private func agreement(_ standing: CloudStanding) -> UIView {
        let agreed = standing.consent > 0 && standing.hasAgreed
        var parts: [UIView] = [small(CloudWords.agreedNote(agreed))]
        if agreed {
            parts.append(
                quiet(CloudWords.takeBack, color: Theme.Color.danger) { [weak self] in self?.askToTakeBack() })
        }
        let group = UIStackView(arrangedSubviews: parts + [links()])
        group.axis = .vertical
        group.spacing = Theme.Spacing.xs
        for part in parts { (part as? UILabel)?.textAlignment = .center }
        return group
    }

    private func askToTakeBack() {
        Theme.Haptics.tap()
        let question = UIAlertController(
            title: CloudWords.takeBack, message: CloudWords.takeBackNote, preferredStyle: .alert)
        question.addAction(
            UIAlertAction(title: CloudWords.takeBack, style: .destructive) { [weak self] _ in
                Task {
                    do { try await CloudDesk.shared.takeBackConsent() } catch {
                        self?.say((error as? CloudRefusal ?? CloudRefusal(.silent)).title)
                    }
                }
            })
        question.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        present(question, animated: true)
    }
}

/// More of them.
extension CloudBalanceViewController {
    private func addPacks() {
        if let salesTrouble {
            let again = quiet(FirstPictureWords.lookAgain) { [weak self] in self?.loadOffers() }
            add(card([label(salesTrouble, .panelDetail, Theme.Color.secondaryLabel), again]))
            return
        }
        let heading = label(CloudWords.needMore, .panelLabel, Theme.Color.secondaryLabel)
        heading.accessibilityTraits = .header
        guard let offers else {
            add(heading)
            return CloudPlans.Pack.allCases.forEach { add(packRow($0, offer: nil)) }
        }
        guard !offers.isEmpty else { return add(small(CloudWords.noPacks)) }
        add(heading)
        offers.forEach { add(packRow($0.pack, offer: $0)) }
    }

    private func packRow(_ pack: CloudPlans.Pack, offer: CloudDesk.Offer?) -> UIView {
        let title = label(CloudWords.pack(pack.pictures), .panelLabel)
        let each = label(offer.map { CloudWords.each($0.each, of: pack) } ?? " ", .panelFootnote, Theme.Color.secondaryLabel)
        for words in [title, each] { words.isAccessibilityElement = false }
        let words = UIStackView(arrangedSubviews: [title, each])
        words.axis = .vertical
        words.spacing = 1
        var look = UIButton.Configuration.filled()
        look.cornerStyle = .capsule
        look.baseBackgroundColor = Theme.Color.accent
        look.baseForegroundColor = Theme.Color.onAccent
        look.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16)
        look.title = offer?.price ?? " "
        look.titleLineBreakMode = .byTruncatingTail
        look.showsActivityIndicator = buying == pack || offer == nil
        look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var next = attributes
            next.font = Theme.Ramp.font(.rowTitleStrong)
            return next
        }
        if look.showsActivityIndicator { look.title = nil }
        let price = UIButton(
            configuration: look, primaryAction: UIAction { [weak self] _ in self?.buy(pack) })
        price.isEnabled = offer != nil && buying == nil
        price.accessibilityLabel = CloudWords.pack(pack.pictures)
        price.accessibilityValue = offer.map { "\($0.price), \(CloudWords.each($0.each, of: pack))" }
        price.accessibilityIdentifier = "cloud.pack.\(pack.pictures)"
        price.setContentCompressionResistancePriority(.required, for: .horizontal)
        price.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [words, price])
        row.spacing = Theme.Spacing.m
        row.alignment = .center
        let ground = card([row])
        ground.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 12)
        return ground
    }

    private func buy(_ pack: CloudPlans.Pack) {
        guard buying == nil else { return }
        Theme.Haptics.tap()
        buying = pack
        say(nil)
        write()
        Task { [weak self] in
            do {
                let outcome = try await CloudDesk.shared.buy(pack, in: self?.view.window?.windowScene)
                self?.settle(outcome)
            } catch {
                self?.settle(error)
            }
        }
    }

    private func settle(_ outcome: CloudDesk.Purchase) {
        buying = nil
        switch outcome {
        case .added(let count):
            Theme.Haptics.success()
            say(CloudWords.added(count))
        case .coming(let count):
            Theme.Haptics.success()
            say(CloudWords.coming(count))
        case .awaitingApproval: say(CloudWords.awaitingApproval)
        case .cancelled: break
        }
        changed()
    }

    private func settle(_ error: any Error) {
        buying = nil
        Theme.Haptics.warning()
        say(error.localizedDescription)
        write()
    }

    private func say(_ words: String?) {
        status.text = words
        status.isHidden = words == nil
        view.setNeedsLayout()
        words.map { UIAccessibility.post(notification: .announcement, argument: $0) }
    }

    /// The other way to more, for somebody without Pro.
    private var proRow: UIView {
        var look = UIButton.Configuration.plain()
        look.title = CloudWords.proIncludes
        look.image = UIImage(systemName: "chevron.forward")
        look.imagePlacement = .trailing
        look.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote, scale: .medium)
        look.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16)
        look.background.backgroundColor = Theme.Color.groupedSurface
        look.background.cornerRadius = Theme.Radius.bubble
        look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var next = attributes
            next.font = Theme.Ramp.font(.panelLabel)
            return next
        }
        let button = UIButton(
            configuration: look,
            primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                Theme.Haptics.tap()
                ProUpgradeViewController.present(from: self, placement: .feature)
            })
        button.contentHorizontalAlignment = .fill
        return button
    }
}
