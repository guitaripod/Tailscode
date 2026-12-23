import TailscodeCore
import UIKit

/// The composer's one pill for model and effort: which machine answers and how hard it is asked
/// to think, in one capsule with two halves.
///
/// The model half is a button that opens the party, and swiping along it steps through the
/// pinned pairs without opening anything. The effort half is the control for the level: one tap
/// lifts the ladder out as a rail (`EffortRailPresenter`) to tap a level on or slide along,
/// holding it charges the power up a rung at a time (`EffortCharge`), and to a screen reader it
/// is an adjustable element that steps one level at a time. Hue is who answers and heat is how hard, so colour sits on the dot and on the bars and
/// the words stay in ink.
@MainActor
final class ModelDialPill: UIView {
    struct Content: Equatable {
        /// What the pill wears: the model's word, or the name the person gave it in their party.
        var modelWord: String
        /// The word in full for a screen reader where the pill wears a given name.
        var said: String?
        var chip: ModelChip?
        var effort: String?
        var options: [String]
        var choosesModel: Bool
        /// The model's id, for the price beside each rung and the word when a level costs more.
        var modelID: String?

        init(
            modelWord: String, chip: ModelChip?, effort: String?, options: [String],
            choosesModel: Bool
        ) {
            self.modelWord = modelWord
            self.chip = chip
            self.effort = effort
            self.options = options
            self.choosesModel = choosesModel
        }

        init(
            word: ModelPillWord, chip: ModelChip?, effort: String?, options: [String],
            choosesModel: Bool
        ) {
            self.init(
                modelWord: word.shown, chip: chip, effort: effort, options: options,
                choosesModel: choosesModel)
            said = word.said == word.shown ? nil : word.said
        }

        /// Whether the model's half reads the same as `other`'s, whatever level either stands on.
        func namesTheModel(as other: Content) -> Bool {
            modelWord == other.modelWord && said == other.said && chip == other.chip && choosesModel == other.choosesModel
        }
    }

    var content = Content(modelWord: "", chip: nil, effort: nil, options: [], choosesModel: true) {
        didSet {
            guard content != oldValue else { return }
            render(since: oldValue)
            keys?.show(options: content.options, effort: content.effort)
        }
    }

    /// The keyboard of the box the pill stands in, which has the same levels on it as keys of its own.
    var keys: PowerKeyboard? {
        didSet {
            guard keys !== oldValue else { return }
            oldValue?.show(options: [], effort: nil)
            keys?.onPick = { [weak self] level in
                guard let self else { return }
                (self.onScrub ?? self.onEffort)?(level)
            }
            keys?.onRest = { [weak self] old in self.map { $0.offerCostTip(from: old, to: $0.content.effort) } }
            keys?.show(options: content.options, effort: content.effort)
        }
    }

    /// A press on the model half: the host opens the party.
    var onOpenModels: (() -> Void)?

    /// A finger on the model half, a tenth of a second before it lifts: the host has what it opens
    /// ready.
    var onReach: (() -> Void)?

    /// The party's names or the naming setting changed, so the word the host set may be stale.
    var onRestate: (() -> Void)?

    var onCycle: ((Int) -> Void)?
    var onEffort: ((String?) -> Void)?

    /// A level reached by sliding along the effort half or the keyboard's row, which a host that plays its own feedback
    /// for a set level can take quietly; without it the slide sets levels through `onEffort`.
    var onScrub: ((String?) -> Void)?
    var footer: ((EffortRung) -> String?)?

    /// A hold on the effort half charging the power: it begins, climbs a rung at a time, and lands
    /// when the finger lifts.
    enum ChargeMoment {
        case began
        case rung(String?)
        case landed
    }

    /// A charge as it happens, for a host that wears each rung at once and saves the blow for when
    /// the charge lands; without it each rung is set like a level reached by sliding.
    var onCharge: ((ChargeMoment) -> Void)?

    /// The screen the rail opens over, and the view it must stay beneath so the thing being aimed
    /// is never covered. Held weakly because the pill lives inside that very view, so a strong
    /// reference would keep a popped chat's whole view tree alive.
    weak var railHost: UIView? {
        didSet { presenter = nil }
    }
    weak var railBelow: UIView? {
        didSet { presenter = nil }
    }

    var isEnabled = true {
        didSet {
            modelButton.isEnabled = isEnabled
            effortZone.alpha = isEnabled ? 1 : 0.5
            keys?.isEnabled = isEnabled
        }
    }

    private let modelButton = UIButton(type: .system)
    private let divider = UIView()
    private let effortZone = EffortZoneView()
    private let effortLabel = UILabel()
    private let meter = EffortMeterView()
    private let row = UIStackView()
    /// A spark on the model's half while a server has news about a model no surface has shown yet
    /// (`ModelNews.hasUnseen`); opening the party shows it and puts the spark out.
    private let spark = UIView()
    private var slotWidth: NSLayoutConstraint!
    private var presenter: EffortRailPresenter?
    private var scrub: EffortScrub?
    private var scrubFrom: String?
    private var charge: (began: CFTimeInterval, climbed: Int, level: String?, from: String?)?
    private var chargeLink: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private let metrics = ChatChrome.chip(on: .touch)

    private func paintFrame() {
        backgroundColor = ChatChip.fillColor(share: ChatChrome.fill(.control).inkShare)
        layer.borderColor = Theme.Color.separator.resolvedColor(with: traitCollection).cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        TouchSlop.area(of: bounds).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled, self.point(inside: point, with: event)
        else { return nil }
        return super.hitTest(
            bounds.contains(point) ? point : TouchSlop.clamped(point, in: bounds), with: event)
    }

    private func build() {
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        paintFrame()

        var config = UIButton.Configuration.plain()
        config.imagePadding = CGFloat(metrics.iconGap)
        config.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: CGFloat(metrics.padding), bottom: 0, trailing: 8)
        config.baseForegroundColor = Theme.Color.label
        config.titleLineBreakMode = .byTruncatingMiddle
        modelButton.configuration = config
        modelButton.addAction(UIAction { [weak self] _ in self?.onReach?() }, for: .touchDown)
        modelButton.addAction(UIAction { [weak self] _ in self?.onOpenModels?() }, for: .touchUpInside)
        modelButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        modelButton.titleLabel?.lineBreakMode = .byTruncatingTail
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            modelButton.addGestureRecognizer(swipe)
        }
        modelButton.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: String(localized: "Previous preset")) {
                [weak self] _ in
                guard let self, self.isEnabled else { return false }
                self.onCycle?(-1)
                return true
            },
            UIAccessibilityCustomAction(name: String(localized: "Next preset")) {
                [weak self] _ in
                guard let self, self.isEnabled else { return false }
                self.onCycle?(1)
                return true
            },
        ]

        divider.backgroundColor = Theme.Color.separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.widthAnchor.constraint(equalToConstant: 1).isActive = true

        effortLabel.font = Theme.Ramp.font(ChatChrome.chipRole)
        effortLabel.textColor = Theme.Color.label
        effortLabel.adjustsFontForContentSizeCategory = true
        effortLabel.textAlignment = .left
        effortLabel.isAccessibilityElement = false
        effortLabel.lineBreakMode = .byTruncatingTail
        effortLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        slotWidth = effortLabel.widthAnchor.constraint(equalToConstant: 0)
        slotWidth.priority = .defaultHigh
        slotWidth.isActive = true

        let chevron = UIImageView(
            image: UIImage(
                systemName: "chevron.up.chevron.down",
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: CGFloat(metrics.iconSize) - 2, weight: .semibold)))
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        let effort = UIStackView(arrangedSubviews: [effortLabel, meter, chevron])
        effort.axis = .horizontal
        effort.alignment = .center
        effort.spacing = CGFloat(metrics.iconGap)
        effort.isUserInteractionEnabled = false
        effort.translatesAutoresizingMaskIntoConstraints = false
        effortZone.addSubview(effort)
        NSLayoutConstraint.activate([
            effort.leadingAnchor.constraint(equalTo: effortZone.leadingAnchor, constant: 8),
            effort.trailingAnchor.constraint(
                equalTo: effortZone.trailingAnchor, constant: -CGFloat(metrics.padding)),
            effort.topAnchor.constraint(equalTo: effortZone.topAnchor),
            effort.bottomAnchor.constraint(equalTo: effortZone.bottomAnchor),
        ])
        effortZone.isAccessibilityElement = true
        effortZone.accessibilityTraits = .adjustable
        effortZone.accessibilityLabel = String(localized: "Effort")
        effortZone.onIncrement = { [weak self] in self?.step(by: 1) }
        effortZone.onDecrement = { [weak self] in self?.step(by: -1) }

        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.3
        let tap = PressGesture(target: self, action: #selector(effortTapped))
        tap.require(toFail: hold)
        effortZone.addGestureRecognizer(tap)
        effortZone.addGestureRecognizer(hold)
        effortZone.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(slid(_:))))
        effortZone.answersPointer(cornerRadius: CGFloat(metrics.height) / 2)
        effortZone.allowsSlide = { [weak self] pan in
            guard let self else { return false }
            let velocity = pan.velocity(in: self)
            return self.isEnabled && ModelEffort.isOffered(options: self.content.options)
                && abs(velocity.x) > abs(velocity.y)
        }

        row.axis = .horizontal
        row.alignment = .fill
        row.spacing = 0
        row.translatesAutoresizingMaskIntoConstraints = false
        [modelButton, divider, effortZone].forEach(row.addArrangedSubview)
        giveTheModelWhatTheLevelLeaves()
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: CGFloat(metrics.height)),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: ModelDialPill, _) in
            view.paintFrame()
            view.render()
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (view: ModelDialPill, _) in view.render()
        }
        buildSpark()
        render()
    }

    /// The level's half keeps its word and its bars whatever the model is called, and the model's
    /// name has the rest of the row: it is cut only when the composer itself runs out of room,
    /// never at a share of the pill while the row beside it stands empty.
    private func giveTheModelWhatTheLevelLeaves() {
        modelButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        effortZone.setContentCompressionResistancePriority(.required, for: .horizontal)
        meter.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    private func buildSpark() {
        spark.isUserInteractionEnabled = false
        spark.layer.cornerRadius = 3.5
        spark.layer.shadowOpacity = 0.8
        spark.layer.shadowRadius = 3
        spark.layer.shadowOffset = .zero
        spark.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spark)
        NSLayoutConstraint.activate([
            spark.widthAnchor.constraint(equalToConstant: 7),
            spark.heightAnchor.constraint(equalToConstant: 7),
            spark.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            spark.trailingAnchor.constraint(equalTo: modelButton.trailingAnchor, constant: -1),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(newsChanged), name: ModelNews.didChange, object: nil)
        for name in ModelPill.changes {
            NotificationCenter.default.addObserver(
                self, selector: #selector(wordsChanged), name: name, object: nil)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: ModelDialPill, _) in
            view.newsChanged()
        }
        newsChanged()
    }

    @objc private func wordsChanged() {
        onRestate?()
    }

    @objc private func newsChanged() {
        let waiting = ModelNews.hasUnseen()
        spark.isHidden = !waiting
        spark.backgroundColor = Theme.Color.accent
        spark.layer.shadowColor = Theme.Color.accent.resolvedColor(with: traitCollection).cgColor
        modelButton.accessibilityHint = waiting ? Localized.text("A server has news about your models") : nil
    }

    /// Says `content`, all of it or only what has changed `since` the pill last said it: a level picked
    /// leaves the model's half and the width of the level's word as they stand.
    private func render(since old: Content? = nil) {
        if old?.namesTheModel(as: content) != true { renderModel() }
        renderEffort(remeasured: old?.options != content.options)
    }

    private func renderModel() {
        var config = modelButton.configuration ?? .plain()
        config.image = content.chip.map { EffortMeterView.dotImage(Theme.Color.modelIdentity($0)) }
            ?? UIImage(
                systemName: "circle",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .semibold))?
            .withTintColor(Theme.Color.tertiaryLabel, renderingMode: .alwaysOriginal)
        var title = AttributedString(content.modelWord)
        title.font = Theme.Ramp.font(ChatChrome.chipRole)
        config.attributedTitle = title
        modelButton.configuration = config
        modelButton.isUserInteractionEnabled = content.choosesModel
        modelButton.accessibilityLabel = String(localized: "Model: \(content.said ?? content.modelWord)")
        modelButton.accessibilityHint =
            content.choosesModel ? String(localized: "Opens your party of models") : nil
    }

    private func renderEffort(remeasured: Bool) {
        let face = ModelDial.face(
            modelWord: content.modelWord, effort: content.effort, options: content.options)
        effortZone.isHidden = !face.showsMeter
        divider.isHidden = !face.showsMeter
        guard face.showsMeter else { return }
        effortLabel.attributedText = Self.effortWord(
            face.effortWord ?? "", isPower: face.isPower, font: effortLabel.font)
        if remeasured {
            let widest = face.slotWords.map {
                ($0 as NSString).size(withAttributes: [.font: effortLabel.font as Any]).width
            }.max() ?? 0
            slotWidth.constant = ceil(widest)
        }
        meter.reading = .init(face: face, level: ModelEffort.surviving(content.effort, options: content.options))
        effortZone.accessibilityValue =
            ModelEffort.surviving(content.effort, options: content.options) == nil
            ? String(localized: "server decides") : face.effortWord
        effortZone.accessibilityHint = String(
            localized: "Opens the levels. Hold to charge up, or swipe up or down to change")
    }

    static func effortWord(_ word: String, isPower: Bool, font: UIFont) -> NSAttributedString {
        guard isPower else {
            return NSAttributedString(
                string: word, attributes: [.font: font, .foregroundColor: Theme.Color.label])
        }
        let text = NSMutableAttributedString()
        for (index, letter) in word.enumerated() {
            text.append(
                NSAttributedString(
                    string: String(letter),
                    attributes: [
                        .font: font,
                        .foregroundColor: Theme.Color.modelRainbowLetter(index, of: word.count),
                    ]))
        }
        return text
    }

    private func railPresenter() -> EffortRailPresenter? {
        if let presenter { return presenter }
        guard let railHost else { return nil }
        let made = EffortRailPresenter(host: railHost, below: railBelow)
        made.footer = { [weak self] rung in self?.footer?(rung) }
        made.onSet = { [weak self] level in self?.pick(level) }
        presenter = made
        return made
    }

    /// Sets a level picked on the rail.
    private func pick(_ level: String?) {
        let old = content.effort
        onEffort?(level)
        offerCostTip(from: old, to: level)
    }

    /// Opens the rail to be tapped, from a key command, a slash command or a tap on the meter.
    func openRail() {
        guard isEnabled, ModelEffort.isOffered(options: content.options),
            let presenter = railPresenter()
        else { return }
        if presenter.isPresented { return presenter.dismiss(committing: false) }
        presenter.present(
            anchor: effortZone, rungs: ModelDial.rungs(options: content.options, model: content.modelID),
            current: ModelEffort.surviving(content.effort, options: content.options))
    }

    @objc private func effortTapped() { openRail() }

    #if DEBUG
        func openMenu() { onOpenModels?() }
    #endif

    /// Sliding along the effort half is the same ladder the rail draws, walked a notch at a time:
    /// hotter toward the end the bars grow to, a tick for every level crossed, the pill itself
    /// showing where the hand is. It stops at both ends rather than wrapping, and never lands on
    /// the server's own stop, exactly like the arrow keys.
    @objc private func slid(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            presenter?.dismiss(committing: false)
            scrubFrom = content.effort
            scrub = EffortScrub(level: ModelEffort.surviving(content.effort, options: content.options))
        case .changed:
            guard var held = scrub else { return }
            let notches = EffortScrub.notches(
                translation: gesture.translation(in: effortZone).x,
                rightToLeft: effortZone.effectiveUserInterfaceLayoutDirection == .rightToLeft)
            for level in held.move(to: notches, options: content.options) {
                Theme.Haptics.notch()
                (onScrub ?? onEffort)?(level)
            }
            scrub = held
        default:
            if scrub != nil { offerCostTip(from: scrubFrom, to: content.effort) }
            scrub = nil
        }
    }

    /// Holding the effort half charges the power: a rung the moment the hold is felt, then rung
    /// after rung, each sooner and felt harder than the last, the pill swelling with each, until
    /// the finger lifts or the ladder runs out. It only climbs, and it never lands on the server's
    /// own stop.
    @objc private func held(_ press: UILongPressGestureRecognizer) {
        switch press.state {
        case .began: beginCharge()
        case .ended, .cancelled, .failed: endCharge()
        default: break
        }
    }

    private func beginCharge() {
        guard isEnabled, ModelEffort.isOffered(options: content.options) else { return }
        presenter?.dismiss(committing: false)
        let level = ModelEffort.surviving(content.effort, options: content.options)
        charge = (CACurrentMediaTime(), 0, level, content.effort)
        onCharge?(.began)
        let link = CADisplayLink(target: self, selector: #selector(charging))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        chargeLink = link
        charging()
    }

    private func endCharge() {
        chargeLink?.invalidate()
        chargeLink = nil
        guard let held = charge else { return }
        charge = nil
        onCharge?(.landed)
        offerCostTip(from: held.from, to: content.effort)
    }

    #if DEBUG
        /// A hold of `seconds` on the effort half, for a scripted walk that has no finger.
        func holdEffort(for seconds: Double) async {
            beginCharge()
            try? await Task.sleep(for: .seconds(seconds))
            endCharge()
        }
    #endif

    @objc private func charging() {
        guard var held = charge else { return }
        let due = EffortCharge.rungs(after: CACurrentMediaTime() - held.began)
        while held.climbed < due {
            let next = ModelDial.step(held.level, by: 1, options: content.options)
            guard next != held.level else {
                chargeLink?.invalidate()
                chargeLink = nil
                break
            }
            HapticEngine.shared.play(.hold, share: EffortCharge.weight(of: held.climbed))
            held.climbed += 1
            held.level = next
            charge = held
            if let onCharge { onCharge(.rung(next)) } else { (onScrub ?? onEffort)?(next) }
            swell()
        }
        charge = held
    }

    /// The effort half swelling for a rung it climbs and springing back.
    private func swell() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        effortZone.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
        UIView.animate(
            withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.55, initialSpringVelocity: 0.8,
            options: [.allowUserInteraction]
        ) { self.effortZone.transform = .identity }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window == nil else { return }
        chargeLink?.invalidate()
        chargeLink = nil
        guard charge != nil else { return }
        charge = nil
        onCharge?(.landed)
    }

    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        guard isEnabled else { return }
        let delta = gesture.direction == .left ? 1 : -1
        Theme.Haptics.selection()
        onCycle?(delta)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let nudge: CGFloat = delta > 0 ? -10 : 10
        modelButton.transform = CGAffineTransform(translationX: nudge, y: 0)
        UIView.animate(
            withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.5
        ) { self.modelButton.transform = .identity }
    }

    /// One level hotter or colder, for a screen reader's increment and decrement.
    private func step(by delta: Int) {
        guard isEnabled, ModelEffort.isOffered(options: content.options) else { return }
        let level = ModelEffort.surviving(content.effort, options: content.options)
        let next = ModelDial.step(level, by: delta, options: content.options)
        guard next != level else { return }
        onEffort?(next)
        offerCostTip(from: level, to: next)
    }

    /// Says once, over the screen the pill sits in, when a level just chosen costs clearly more
    /// than the one it replaced (`EffortCostTip`), with a way to never hear it again.
    func offerCostTip(from old: String?, to new: String?) {
        EffortCostTipAlert.offer(model: content.modelID, from: old, to: new, over: self)
    }
}

/// The effort half of the pill, which has to say that it can be adjusted.
@MainActor
private final class EffortZoneView: UIView {
    var onIncrement: (() -> Void)?
    var onDecrement: (() -> Void)?
    var allowsSlide: ((UIPanGestureRecognizer) -> Bool)?

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let allowsSlide else {
            return super.gestureRecognizerShouldBegin(gestureRecognizer)
        }
        return allowsSlide(pan)
    }

    override func accessibilityIncrement() { onIncrement?() }
    override func accessibilityDecrement() { onDecrement?() }
}
