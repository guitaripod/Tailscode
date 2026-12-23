import TailscodeCore
import UIKit

/// The one chip for model and effort: which machine answers and how hard it is asked to think, in
/// one capsule with two halves.
///
/// It stands beside a message box and never in it: leading the row of facts over a chat, among the
/// pills over Home's box, on the new-chat sheet. The model half wears its maker's mark, opens the
/// models, and swiping along it steps through the pinned pairs without opening anything. The level
/// half is there while nothing else says the level: a keyboard with a row of levels on it does
/// (`PowerKeyboard.stands`), so the half folds away as that row comes and is back as it goes. One
/// tap on it lifts the ladder out as a rail (`EffortRailPresenter`) to tap a level on or slide
/// along, holding it charges the power up a rung at a time (`EffortCharge`), and to a screen
/// reader it is an adjustable element that steps one level at a time. Hue is who answers and heat
/// is how hard, so colour sits on the mark and on the bars and the words stay in ink.
@MainActor
final class ModelDialPill: UIView {
    /// Where the chip is worn, which is all that decides its size and what it stands on.
    enum Seat {
        /// Leading the row of facts over a chat's box.
        case strip
        /// Among the pills over Home's box, beside where the chat will run.
        case lane
        /// A control of its own on a page.
        case form

        fileprivate var metrics: ChatChrome.ChipMetrics {
            self == .form ? ChatChrome.chip(on: .touch) : ChatChrome.factChip(on: .touch)
        }
        fileprivate var role: TypeRole { self == .form ? ChatChrome.chipRole : ChatChrome.factRole(on: .touch) }
        fileprivate var markSide: CGFloat { self == .form ? 16 : 14 }
        fileprivate var barScale: CGFloat { self == .form ? 1 : 0.8 }
        fileprivate var fill: ChatChrome.Fill {
            switch self {
            case .strip: ChatChrome.leadFill
            case .lane: ChatChrome.choiceFill
            case .form: ChatChrome.fill(.control)
            }
        }
        /// Whether the level is said in a word beside its bars: Home's pills keep that room for
        /// where the chat will run, and its bars and their colour say the level alone.
        fileprivate var spellsLevel: Bool { self != .lane }
    }

    struct Content: Equatable {
        /// What the pill wears: the model's word, or the name the person gave it in their party.
        var modelWord: String
        /// The word in full for a screen reader where the pill wears a given name.
        var said: String?
        var chip: ModelChip?
        /// The mark of the company that makes the model.
        var mark: BrandMark?
        var effort: String?
        var options: [String]
        var choosesModel: Bool
        /// The model's id, for the price beside each rung and the word when a level costs more.
        var modelID: String?

        init(
            modelWord: String, chip: ModelChip?, mark: BrandMark? = nil, effort: String?, options: [String],
            choosesModel: Bool
        ) {
            self.modelWord = modelWord
            self.chip = chip
            self.mark = mark
            self.effort = effort
            self.options = options
            self.choosesModel = choosesModel
        }

        init(
            word: ModelPillWord, chip: ModelChip?, mark: BrandMark? = nil, effort: String?, options: [String],
            choosesModel: Bool
        ) {
            self.init(
                modelWord: word.shown, chip: chip, mark: mark, effort: effort, options: options,
                choosesModel: choosesModel)
            said = word.said == word.shown ? nil : word.said
        }

        /// Whether the model's half reads the same as `other`'s, whatever level either stands on.
        func namesTheModel(as other: Content) -> Bool {
            modelWord == other.modelWord && said == other.said && chip == other.chip && mark == other.mark
                && choosesModel == other.choosesModel
        }
    }

    var content = Content(modelWord: "", chip: nil, effort: nil, options: [], choosesModel: true) {
        didSet {
            guard content != oldValue else { return }
            render(since: oldValue)
            keys?.show(options: content.options, effort: content.effort)
        }
    }

    /// The keyboard of the box the chip speaks for, which has the same levels on it as keys of its own.
    var keys: PowerKeyboard? {
        didSet {
            guard keys !== oldValue else { return }
            oldValue?.show(options: [], effort: nil)
            oldValue?.onStand = nil
            keys?.onPick = { [weak self] level in
                guard let self else { return }
                (self.onScrub ?? self.onEffort)?(level)
            }
            keys?.onRest = { [weak self] old in self.map { $0.offerCostTip(from: old, to: $0.content.effort) } }
            keys?.onStand = { [weak self] in self?.foldLevel() }
            keys?.show(options: content.options, effort: content.effort)
            foldLevel()
        }
    }

    /// A press on the model half: the host opens the models.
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
    /// is never covered. Held weakly because the chip lives inside that very screen, so a strong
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
            effortLabel.alpha = isEnabled ? 1 : 0.5
            meter.alpha = isEnabled ? 1 : 0.5
            keys?.isEnabled = isEnabled
        }
    }

    private let seat: Seat
    private let modelButton = UIButton(type: .system)
    private let effortZone = EffortZoneView()
    private let effortLabel = UILabel()
    private let meter = EffortMeterView()
    private let row = UIStackView()
    /// A spark on the model's half while a server has news about a model no surface has shown yet
    /// (`ModelNews.hasUnseen`); opening the models shows it and puts the spark out.
    private let spark = UIView()
    /// Folds the level's half away, to the air the model's half then ends on.
    private lazy var fold = effortZone.widthAnchor.constraint(equalToConstant: Self.ending)
    private static let ending: CGFloat = 3
    private var presenter: EffortRailPresenter?
    private var scrub: EffortScrub?
    private var scrubFrom: String?
    private var charge: (began: CFTimeInterval, climbed: Int, level: String?, from: String?)?
    private var chargeLink: CADisplayLink?

    init(on seat: Seat) {
        self.seat = seat
        super.init(frame: .zero)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A chip over a box is a colour of its own, never a share of the ink laid on what is under it,
    /// so no words of a chat or a list show through.
    private func paintFrame() {
        backgroundColor = ChatChip.fillColor(seat.fill)
        layer.borderWidth = seat == .form ? 1 : 0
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
        let metrics = seat.metrics
        layer.cornerCurve = .continuous
        paintFrame()

        var config = UIButton.Configuration.plain()
        config.imagePadding = CGFloat(metrics.iconGap)
        config.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: CGFloat(metrics.padding) - 1, bottom: 0, trailing: CGFloat(metrics.padding) - Self.ending)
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

        effortLabel.font = Theme.Ramp.font(seat.role)
        effortLabel.textColor = Theme.Color.secondaryLabel
        effortLabel.adjustsFontForContentSizeCategory = true
        effortLabel.isAccessibilityElement = false
        effortLabel.lineBreakMode = .byClipping
        effortLabel.isHidden = !seat.spellsLevel
        meter.scale = seat.barScale

        let effort = UIStackView(arrangedSubviews: [effortLabel, meter])
        effort.axis = .horizontal
        effort.alignment = .center
        effort.spacing = CGFloat(metrics.iconGap) + 1
        effort.isUserInteractionEnabled = false
        effort.translatesAutoresizingMaskIntoConstraints = false
        effortZone.clipsToBounds = true
        effortZone.addSubview(effort)
        let ending = effort.trailingAnchor.constraint(
            equalTo: effortZone.trailingAnchor, constant: -CGFloat(metrics.padding))
        ending.priority = UILayoutPriority(900)
        NSLayoutConstraint.activate([
            effort.leadingAnchor.constraint(equalTo: effortZone.leadingAnchor),
            ending,
            effort.topAnchor.constraint(equalTo: effortZone.topAnchor),
            effort.bottomAnchor.constraint(equalTo: effortZone.bottomAnchor),
        ])
        effortZone.alpha = 0
        effortZone.isUserInteractionEnabled = false
        effortZone.isAccessibilityElement = false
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
        [modelButton, effortZone].forEach(row.addArrangedSubview)
        giveTheModelWhatTheLevelLeaves()
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: CGFloat(metrics.height)),
            fold,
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
    /// name has the rest of the row: it is cut only when the row itself runs out of room, never at
    /// a share of the chip while the row beside it stands empty.
    private func giveTheModelWhatTheLevelLeaves() {
        modelButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        effortZone.setContentCompressionResistancePriority(.required, for: .horizontal)
        effortLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        meter.setContentCompressionResistancePriority(.required, for: .horizontal)
        meter.setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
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

    /// Says `content`, all of it or only what has changed `since` the chip last said it: a level
    /// picked leaves the model's half as it stands. A chip on the screen takes its new width in one
    /// move, and what stands after it goes along.
    private func render(since old: Content? = nil) {
        if old?.namesTheModel(as: content) != true { renderModel() }
        renderEffort()
        guard old != nil, window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            (self.superview ?? self).layoutIfNeeded()
        }
    }

    private func renderModel() {
        var config = modelButton.configuration ?? .plain()
        config.image = modelImage
        var title = AttributedString(content.modelWord)
        title.font = Theme.Ramp.font(seat.role)
        config.attributedTitle = title
        modelButton.configuration = config
        modelButton.isUserInteractionEnabled = content.choosesModel
        modelButton.accessibilityLabel = String(localized: "Model: \(content.said ?? content.modelWord)")
        modelButton.accessibilityHint =
            content.choosesModel ? String(localized: "Opens your models") : nil
    }

    /// The maker's own mark in its own colour, the house's dot for a maker whose mark is not here,
    /// and a hollow one while the server chooses.
    private var modelImage: UIImage? {
        if let mark = content.mark {
            return BrandMarkImage.template(mark, side: seat.markSide)
                .withTintColor(Theme.Color.brandMark(mark).resolvedColor(with: traitCollection), renderingMode: .alwaysOriginal)
        }
        if let chip = content.chip { return EffortMeterView.dotImage(Theme.Color.modelIdentity(chip)) }
        return UIImage(
            systemName: "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .semibold))?
            .withTintColor(Theme.Color.tertiaryLabel, renderingMode: .alwaysOriginal)
    }

    private func renderEffort() {
        let face = ModelDial.face(
            modelWord: content.modelWord, effort: content.effort, options: content.options)
        takesLevels = face.showsMeter
        foldLevel()
        guard face.showsMeter else {
            effortZone.accessibilityValue = nil
            effortZone.accessibilityHint = nil
            return
        }
        effortLabel.attributedText = Self.effortWord(
            face.effortWord ?? "", isPower: face.isPower, font: effortLabel.font, ink: Theme.Color.secondaryLabel)
        meter.reading = .init(face: face, level: ModelEffort.surviving(content.effort, options: content.options))
        effortZone.accessibilityValue =
            ModelEffort.surviving(content.effort, options: content.options) == nil
            ? String(localized: "server decides") : face.effortWord
        effortZone.accessibilityHint = String(
            localized: "Opens the levels. Hold to charge up, or swipe up or down to change")
    }

    private var takesLevels = false

    /// Whether the chip says the level: the model takes one, and no row of levels is on the
    /// keyboard saying it already.
    var showsLevel: Bool { takesLevels && keys?.stands != true }

    /// Folds the level's half away or out again, along with the keyboard whose row says the level
    /// meanwhile, in its time and on its curve.
    private func foldLevel() {
        guard fold.isActive == showsLevel else { return }
        let shown = showsLevel
        effortZone.isUserInteractionEnabled = shown
        effortZone.isAccessibilityElement = shown
        fold.isActive = !shown
        guard window != nil else {
            effortZone.alpha = shown ? 1 : 0
            return
        }
        KeyboardPlace.pace {
            self.effortZone.alpha = shown ? 1 : 0
            (self.superview ?? self).layoutIfNeeded()
        }
    }

    static func effortWord(
        _ word: String, isPower: Bool, font: UIFont, ink: UIColor = Theme.Color.label
    ) -> NSAttributedString {
        guard isPower else {
            return NSAttributedString(string: word, attributes: [.font: font, .foregroundColor: ink])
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
            anchor: showsLevel ? effortZone : self, rungs: ModelDial.rungs(options: content.options, model: content.modelID),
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
