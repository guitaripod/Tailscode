import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// The lake at the head of the page and the sun on it. A finger that goes sideways over it takes
/// the sun along: the sky turns to that hour, the lights of the hour burn brighter, and what the
/// hour held is said under it. Anything else a finger does scrolls the page.
final class JournalLakeStage: UIView, UIGestureRecognizerDelegate {
    private static let settle: Duration = .seconds(3)

    private let lake: LakeView?
    private let pill = Theme.Glass.view()
    private let time = JournalStyle.label(.systemFont(ofSize: 15, weight: .semibold), Theme.Color.onGlass, lines: 1)
    private let detail = JournalStyle.label(.systemFont(ofSize: 13, weight: .regular), Theme.Color.onGlassSecondary, lines: 1)
    private let hours = UIView()
    private var ticks: [UILabel] = []
    private var page: JournalPage?
    private var land: JournalLake?
    private var span: JournalSpan?
    private var hour: Int?
    private var sunAt: CGFloat = 0.5
    private var isGathering = false
    private var letGo: Task<Void, Never>?
    private var pillPlace: NSLayoutConstraint?
    private(set) lazy var slide = UIPanGestureRecognizer(target: self, action: #selector(slid))

    /// How much of its top lies under the bar.
    var barHeight: CGFloat = 0 { didSet { lake?.inset = barHeight } }
    /// Told when night comes over the sky or goes, for the bar that lies on it.
    var onNight: ((Bool) -> Void)?
    private(set) var isNight = false {
        didSet {
            guard isNight != oldValue else { return }
            pill.overrideUserInterfaceStyle = isNight ? .dark : .unspecified
            onNight?(isNight)
        }
    }
    /// Whether the page has scrolled it away or lies under another.
    var isUnseen = false { didSet { lake?.isUnseen = isUnseen } }

    override init(frame: CGRect) {
        lake = LakeView.isSupported ? LakeView() : nil
        super.init(frame: frame)
        clipsToBounds = false
        if let lake {
            lake.translatesAutoresizingMaskIntoConstraints = false
            addSubview(lake)
            NSLayoutConstraint.activate([
                lake.topAnchor.constraint(equalTo: topAnchor), lake.bottomAnchor.constraint(equalTo: bottomAnchor),
                lake.leadingAnchor.constraint(equalTo: leadingAnchor), lake.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }
        hours.isUserInteractionEnabled = false
        hours.isAccessibilityElement = false
        addSubview(hours)
        setUpPill()
        slide.delegate = self
        slide.maximumNumberOfTouches = 1
        addGestureRecognizer(slide)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = String(localized: "Hours")
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (stage: Self, _) in stage.dress() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(motionChanged), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        dress()
        motionChanged()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func setUpPill() {
        let words = UIStackView(arrangedSubviews: [time, detail])
        words.axis = .vertical
        words.alignment = .center
        words.spacing = 1
        words.translatesAutoresizingMaskIntoConstraints = false
        pill.translatesAutoresizingMaskIntoConstraints = false
        pill.contentView.addSubview(words)
        pill.isUserInteractionEnabled = false
        pill.alpha = 0
        if #available(iOS 26.0, *) {
            pill.cornerConfiguration = .capsule()
        } else {
            pill.layer.cornerRadius = 22
            pill.clipsToBounds = true
        }
        addSubview(pill)
        let place = pill.centerXAnchor.constraint(equalTo: leftAnchor)
        place.priority = .defaultHigh
        pillPlace = place
        NSLayoutConstraint.activate([
            words.topAnchor.constraint(equalTo: pill.contentView.topAnchor, constant: 7),
            words.bottomAnchor.constraint(equalTo: pill.contentView.bottomAnchor, constant: -8),
            words.leadingAnchor.constraint(equalTo: pill.contentView.leadingAnchor, constant: 18),
            words.trailingAnchor.constraint(equalTo: pill.contentView.trailingAnchor, constant: -18),
            place,
            pill.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 14),
            pill.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            NSLayoutConstraint(
                item: pill, attribute: .top, relatedBy: .equal, toItem: self, attribute: .bottom, multiplier: Self.pillLine, constant: 0),
        ])
    }

    private static let pillLine: CGFloat = 0.755
    private static let tickLine: CGFloat = 0.672

    /// Whether the land under the sky is already this page's.
    func holds(_ reading: JournalReading) -> Bool { span == reading.span && page == reading.page }

    /// - Parameter drawn: the page's land, where it was drawn away from the interface's thread.
    func show(_ reading: JournalReading, drawn: JournalLake? = nil) {
        let isNew = span != reading.span
        if isNew || page != reading.page {
            span = reading.span
            page = reading.page
            land = drawn ?? reading.page.map(JournalLake.init) ?? JournalLake(waiting: reading.span)
        }
        isGathering = reading.phase == .gathering
        if isNew {
            setTicks(reading.span)
            release(at: nil)
        }
        if let land { lake?.show(land, of: reading.span, weather: JournalWeather(reading.phase, hasPage: reading.page != nil)) }
        rest()
    }

    /// Words landed on the page.
    func stroke() { lake?.stroke() }

    /// Goes along with the page at less than its pace, and grows from its foot where the page is
    /// pulled past its top.
    func follow(offset: CGFloat) {
        guard let lake, bounds.height > 0 else { return }
        if offset < 0 {
            let scale = (bounds.height - offset) / bounds.height
            lake.transform = CGAffineTransform(translationX: 0, y: offset / 2).scaledBy(x: scale, y: scale)
        } else {
            lake.transform = CGAffineTransform(translationX: 0, y: offset * 0.14)
        }
        alpha = 1 - min(max(offset / bounds.height - 0.4, 0) / 0.38, 1)
        isUnseen = offset > bounds.height
    }

    private func dress() {
        let ground = MeterInk(Theme.Color.groupedBackground, traitCollection).rgb
        lake?.dress = LakeDress(ground: ground, isDark: ground.red * 0.21 + ground.green * 0.72 + ground.blue * 0.07 < 0.4)
        let dark = traitCollection.userInterfaceStyle == .dark
        ticks.forEach { $0.textColor = UIColor.white.withAlphaComponent(dark ? 0.62 : 0.86) }
    }

    @objc private func motionChanged() { lake?.isStill = UIAccessibility.isReduceMotionEnabled }

    override func layoutSubviews() {
        super.layoutSubviews()
        hours.frame = bounds
        for (index, tick) in ticks.enumerated() {
            tick.sizeToFit()
            let share = span?.isWeek == true ? (CGFloat(index) + 0.5) / CGFloat(ticks.count) : CGFloat(index + 1) / CGFloat(ticks.count + 1)
            tick.center = CGPoint(x: bounds.width * share, y: bounds.height * Self.tickLine + tick.bounds.height / 2 + 4)
        }
        movePill(animated: false)
    }

    /// The hours along the shore, or the days.
    private func setTicks(_ span: JournalSpan) {
        ticks.forEach { $0.removeFromSuperview() }
        let names: [String]
        if span.isWeek {
            names = span.days().map { JournalWords.weekday($0) }
        } else {
            let start = span.interval().start
            names = [6, 12, 18].map { start.addingTimeInterval(Double($0) * 3600).formatted(.dateTime.hour()) }
        }
        ticks = names.map { name in
            let label = JournalStyle.label(.systemFont(ofSize: 11, weight: .semibold), .white, lines: 1)
            label.text = name
            label.layer.shadowColor = UIColor.black.cgColor
            label.layer.shadowOpacity = 0.35
            label.layer.shadowRadius = 3
            label.layer.shadowOffset = .zero
            hours.addSubview(label)
            return label
        }
        dress()
        setNeedsLayout()
    }
}

extension JournalLakeStage {
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === slide else { return true }
        let speed = slide.velocity(in: self)
        return page?.isQuiet == false && abs(speed.x) > abs(speed.y) * 1.2
    }

    @objc private func slid(_ pan: UIPanGestureRecognizer) {
        let at = pan.location(in: self)
        switch pan.state {
        case .began, .changed:
            letGo?.cancel()
            take(to: at.x / max(bounds.width, 1))
        case .ended, .cancelled, .failed: release(at: Self.settle)
        default: break
        }
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        let at = tap.location(in: self)
        lake?.drop(at: at)
        guard page?.isQuiet == false else { return }
        take(to: at.x / max(bounds.width, 1))
        release(at: Self.settle)
    }

    /// Puts the sun over an hour.
    private func take(to share: CGFloat) {
        guard let page, !page.hours.isEmpty else { return }
        let x = Double(min(max(share, 0), 1))
        lake?.hold(x)
        let next = JournalLake.hour(at: x, of: page.hours.count)
        let was = hour.map(page.stop)
        hour = next
        if page.stop(of: next) != was {
            page.isStill(at: page.stop(of: next)) ? Theme.Haptics.selection() : Theme.Haptics.notch()
            sayHour()
        }
        sunAt = CGFloat(x)
        movePill(animated: true)
    }

    /// Lets the sun go back to where the page put it, at once or after a while.
    private func release(at wait: Duration?) {
        letGo?.cancel()
        guard let wait else {
            hour = nil
            lake?.hold(nil)
            return
        }
        letGo = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            hour = nil
            lake?.hold(nil)
            rest()
        }
    }

    private func rest() {
        guard hour == nil else { return }
        sunAt = CGFloat(land?.rest ?? 0.5)
        if page == nil, let span, isGathering {
            time.text = JournalWords.gathering(span)
            detail.text = nil
            detail.isHidden = true
            accessibilityValue = time.text
            sunAt = 0.5
            movePill(animated: false)
            return UIView.animate(withDuration: 0.4, delay: 0.5) { self.pill.alpha = 1 }
        }
        detail.isHidden = false
        guard let page, !page.isQuiet else {
            accessibilityValue = page.map { JournalWords.land($0) }
            return UIView.animate(withDuration: 0.3) { self.pill.alpha = 0 }
        }
        hour = nil
        say(at: JournalLake.hour(at: Double(sunAt), of: page.hours.count))
        movePill(animated: true)
    }

    private func sayHour() { if let hour { say(at: hour) } }

    private func say(at index: Int) {
        guard let page, page.hours.indices.contains(index) else { return }
        let words = JournalWords.hour(page, at: index)
        time.text = words.time
        detail.text = words.detail
        accessibilityValue = words.time + ", " + words.detail
        if pill.alpha == 0 { UIView.animate(withDuration: 0.5, delay: 0.2) { self.pill.alpha = 1 } }
    }

    private func movePill(animated: Bool) {
        isNight = lake != nil && JournalLake.daylight(at: Double(sunAt), days: span?.dayCount ?? 1) < 0.3
        guard let pillPlace, bounds.width > 0 else { return }
        let next = bounds.width * sunAt
        guard abs(pillPlace.constant - next) > 0.5 else { return }
        pillPlace.constant = next
        guard animated, pill.alpha > 0, !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.layoutIfNeeded()
        }
    }

    #if DEBUG
        /// Holds the sun over an hour, for a picture.
        func tourSun(to share: Double) {
            letGo?.cancel()
            take(to: CGFloat(share))
        }
    #endif

    override func accessibilityIncrement() { stepHour(by: 1) }
    override func accessibilityDecrement() { stepHour(by: -1) }

    private func stepHour(by step: Int) {
        guard let page, !page.hours.isEmpty else { return }
        let count = page.stops
        let from = page.stop(of: hour ?? JournalLake.hour(at: Double(sunAt), of: page.hours.count))
        take(to: (CGFloat(min(max(from + step, 0), count - 1)) + 0.5) / CGFloat(count))
    }
}
