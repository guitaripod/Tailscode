import TailscodeCore
import UIKit

/// Who answers a chat and how hard, at the trailing end of the bar whose middle is the agent's face.
///
/// The maker's mark, the model's name, and under it what is worth knowing about the model as it stands:
/// the level as bars in their own heat, never as a word, and how much it can hold. It takes the room the
/// bar has and gives up what matters least first (`Fit`): the server, the window, the bars, then the
/// name, which is set smaller before it is cut, until the mark stands alone. A finger down on it opens
/// the models; there is nothing else here to wait for, so nothing waits for the finger to lift.
@MainActor
final class ModelBarView: UIControl {
    struct Content: Equatable {
        var model = ModelDialPill.Content(modelWord: "", chip: nil, effort: nil, options: [], choosesModel: true)
        /// How many tokens the model holds, where anybody knows.
        var window: Int?
        /// The server that runs it, said where the bar is a desk's width.
        var server: String?

        /// The words beside the bars, the most useful first.
        fileprivate func details(all: Bool) -> [String] {
            [window.map(ModelBarView.holds), all ? server : nil].compactMap { $0 }
        }
    }

    var content = Content() {
        didSet {
            guard content != oldValue else { return }
            render()
        }
    }

    var onOpen: (() -> Void)?
    /// The party's names or the naming setting changed, so the name the host set may be stale.
    var onRestate: (() -> Void)?
    /// Steps through the party, for a screen reader, which has no swipe of its own along a bar.
    var onCycle: ((Int) -> Void)?
    /// Steps the level, for a screen reader: hotter or colder by one.
    var onStep: ((Int) -> Void)?

    /// Whether it stands on the glass of the bar it is a button of, rather than on its own.
    var isBare = false {
        didSet { if #available(iOS 26.0, *) { ground.isHidden = isBare } }
    }
    /// The widest it may be, never less than its mark needs.
    var most: CGFloat? {
        didSet {
            guard most != oldValue else { return }
            narrow.constant = max(Self.height, (most ?? 0).rounded(.down))
            narrow.isActive = most != nil
        }
    }

    private lazy var narrow = widthAnchor.constraint(lessThanOrEqualToConstant: Self.height)
    private let ground = ModelBarView.makeGround()
    private let mark = UIImageView()
    private let name = UILabel()
    private let meter = EffortMeterView()
    private let detail = UILabel()
    /// Lit while a server has news about a model no surface has shown yet (`ModelNews.hasUnseen`).
    private let spark = UIView()
    private var showsMeter = false
    /// The width the bar was last told it wants.
    private var told: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// What a bar's own buttons stand on: glass where the system's do, a quiet fill before it.
    private static func makeGround() -> UIView {
        if #available(iOS 26.0, *) {
            let glass = Theme.Glass.view()
            glass.cornerConfiguration = .capsule()
            return glass
        }
        let fill = UIView()
        fill.backgroundColor = .tertiarySystemFill
        fill.layer.cornerCurve = .continuous
        return fill
    }

    private func build() {
        translatesAutoresizingMaskIntoConstraints = false
        maximumContentSizeCategory = .extraExtraLarge
        ground.isUserInteractionEnabled = false
        mark.contentMode = .center
        name.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15, weight: .semibold))
        name.textColor = Theme.Color.label
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.6
        detail.font = Theme.Ramp.font(.panelDetail)
        detail.textColor = Theme.Color.secondaryLabel
        for label in [name, detail] {
            label.adjustsFontForContentSizeCategory = true
            label.lineBreakMode = .byTruncatingTail
            label.isAccessibilityElement = false
        }
        meter.scale = 0.8
        spark.isUserInteractionEnabled = false
        spark.layer.cornerRadius = Self.sparkSide / 2
        [ground, mark, name, meter, detail, spark].forEach(addSubview)

        addAction(UIAction { [weak self] _ in self?.press() }, for: .touchDown)
        isAccessibilityElement = true
        accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: String(localized: "Previous preset")) { [weak self] _ in self?.cycle(-1) ?? false },
            UIAccessibilityCustomAction(name: String(localized: "Next preset")) { [weak self] _ in self?.cycle(1) ?? false },
        ]
        hoverStyle = UIHoverStyle(effect: .highlight, shape: .capsule)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(UILayoutPriority(760), for: .horizontal)
        let height = heightAnchor.constraint(equalToConstant: Self.height)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([height, widthAnchor.constraint(greaterThanOrEqualToConstant: Self.height)])

        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self,
            UITraitHorizontalSizeClass.self,
        ]) { (view: ModelBarView, _) in view.render() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(newsChanged), name: ModelNews.didChange, object: nil)
        for change in ModelPill.changes {
            NotificationCenter.default.addObserver(self, selector: #selector(wordsChanged), name: change, object: nil)
        }
        render()
    }

    private static let height: CGFloat = {
        if #available(iOS 26.0, *) { return 44 }
        return 36
    }()
    private static let sparkSide: CGFloat = 7

    @objc private func wordsChanged() { onRestate?() }

    @objc private func newsChanged() {
        spark.isHidden = !ModelNews.hasUnseen()
        spark.backgroundColor = Theme.Color.accent
        speak()
    }

    private func press() {
        guard content.model.choosesModel else { return }
        onOpen?()
    }

    private func cycle(_ delta: Int) -> Bool {
        guard isEnabled, content.model.choosesModel, let onCycle else { return false }
        onCycle(delta)
        return true
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
            }
        }
    }

    private func render() {
        let model = content.model
        mark.image = model.markImage(side: 18, in: traitCollection)
        name.text = model.modelWord
        let face = ModelDial.face(modelWord: model.modelWord, effort: model.effort, options: model.options)
        showsMeter = face.showsMeter
        meter.reading = .init(face: face, level: ModelEffort.surviving(model.effort, options: model.options))
        newsChanged()
        tellWidth()
        setNeedsLayout()
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.22, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            (self.superview ?? self).layoutIfNeeded()
        }
    }

    private func speak() {
        let model = content.model
        let level = ModelEffort.surviving(model.effort, options: model.options)
        accessibilityLabel = String(localized: "Model: \(model.said ?? model.modelWord)")
        accessibilityValue = [
            showsMeter ? "\(String(localized: "Effort")): \(level ?? String(localized: "server decides"))" : nil,
            content.window.map(Self.holds),
        ].compactMap { $0 }.joined(separator: ", ")
        accessibilityHint = !spark.isHidden
            ? Localized.text("A server has news about your models")
            : model.choosesModel ? String(localized: "Opens your models") : nil
        accessibilityTraits = showsMeter ? [.button, .adjustable] : .button
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        TouchSlop.area(of: bounds).contains(point)
    }

    override func accessibilityActivate() -> Bool {
        press()
        return content.model.choosesModel
    }

    override func accessibilityIncrement() { onStep?(1) }
    override func accessibilityDecrement() { onStep?(-1) }

    override var accessibilityPath: UIBezierPath? {
        get { UIBezierPath(roundedRect: UIAccessibility.convertToScreenCoordinates(bounds, in: self), cornerRadius: bounds.height / 2) }
        set {}
    }

    /// A model's window in as few signs as it takes: "1M", "262k", "1.5M".
    nonisolated static func holds(_ tokens: Int) -> String {
        let (value, unit) = tokens >= 1_000_000 ? (Double(tokens) / 1_000_000, "M") : (Double(tokens) / 1000, "k")
        let figure = unit == "M" ? (value * 10).rounded() / 10 : value.rounded()
        return figure.formatted(.number.precision(.fractionLength(0...1)).grouping(.never)) + unit
    }
}

extension ModelBarView {
    private static let sides: CGFloat = 13
    private static let markSide: CGFloat = 18
    private static let markGap: CGFloat = 7
    private static let detailGap: CGFloat = 6
    /// The least of a name that still names it.
    static let leastName: CGFloat = 34

    /// What of the content a width has room for, given up from the least useful end.
    struct Fit: Equatable {
        var showsName = false
        var showsMeter = false
        /// How many of the details are said.
        var details = 0
    }

    /// - Parameters:
    ///   - room: what the words have, the mark and the ends taken off.
    ///   - meter: how wide the bars are, or nothing where the model takes no level.
    ///   - details: how wide the details are together, one of them, then two, and so on.
    nonisolated static func fit(room: CGFloat, name: CGFloat, meter: CGFloat?, details: [CGFloat], least: CGFloat = 34) -> Fit {
        guard room >= min(name, least) else { return Fit() }
        var fit = Fit(showsName: true)
        if let meter { fit.showsMeter = meter <= room }
        let left = meter.map { fit.showsMeter ? room - $0 - 6 : -1 } ?? room
        fit.details = details.lastIndex { $0 <= left }.map { $0 + 1 } ?? 0
        return fit
    }

    private var details: [String] { content.details(all: traitCollection.horizontalSizeClass == .regular) }

    private var barsWidth: CGFloat { ceil(meter.intrinsicContentSize.width) }

    private func words(_ count: Int) -> String { details.prefix(count).joined(separator: " · ") }

    private func width(of text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: detail.font as Any]).width)
    }

    override var intrinsicContentSize: CGSize {
        let bars = showsMeter ? barsWidth : 0
        let said = details.isEmpty ? 0 : width(of: words(details.count))
        let second = bars + said + (bars > 0 && said > 0 ? Self.detailGap : 0)
        let text = max(ceil(name.intrinsicContentSize.width), second)
        return CGSize(width: Self.sides * 2 + Self.markSide + Self.markGap + text, height: Self.height)
    }

    /// Has the bar ask again how wide it wants to be.
    private func tellWidth() {
        told = intrinsicContentSize.width
        invalidateIntrinsicContentSize()
    }

    /// The bars and the letters take their size from the window they come into, after the bar has asked.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { tellWidth() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if told != intrinsicContentSize.width { tellWidth() }
        ground.frame = bounds
        if #unavailable(iOS 26.0) { ground.layer.cornerRadius = bounds.height / 2 }
        let room = ceil(bounds.width - Self.sides * 2 - Self.markSide - Self.markGap)
        let bars = CGSize(width: barsWidth, height: ceil(meter.intrinsicContentSize.height))
        let fit = Self.fit(
            room: room, name: ceil(name.intrinsicContentSize.width), meter: showsMeter ? bars.width : nil,
            details: details.indices.map { width(of: words($0 + 1)) }, least: Self.leastName)
        name.isHidden = !fit.showsName
        meter.isHidden = !fit.showsMeter
        detail.isHidden = fit.details == 0
        detail.text = words(fit.details)

        let markX = fit.showsName ? Self.sides : (bounds.width - Self.markSide) / 2
        place(mark, CGRect(x: markX, y: (bounds.height - Self.markSide) / 2, width: Self.markSide, height: Self.markSide))
        place(spark, CGRect(x: markX + Self.markSide - 3, y: mark.frame.minY - 3, width: Self.sparkSide, height: Self.sparkSide))
        guard fit.showsName else { return }
        let x = Self.sides + Self.markSide + Self.markGap
        let nameHeight = ceil(name.intrinsicContentSize.height), detailHeight = ceil(detail.font.lineHeight)
        let hasSecond = fit.showsMeter || fit.details > 0
        let top = (bounds.height - nameHeight - (hasSecond ? detailHeight : 0)) / 2
        place(name, CGRect(x: x, y: top, width: room, height: nameHeight))
        let middle = top + nameHeight + detailHeight / 2
        place(meter, CGRect(x: x, y: middle - bars.height / 2, width: bars.width, height: bars.height))
        let start = fit.showsMeter ? bars.width + Self.detailGap : 0
        place(detail, CGRect(x: x + start, y: middle - detailHeight / 2, width: room - start, height: detailHeight))
    }

    /// Stands a part where a page read from the left has it, or its mirror.
    private func place(_ part: UIView, _ frame: CGRect) {
        var frame = frame
        if effectiveUserInterfaceLayoutDirection == .rightToLeft { frame.origin.x = bounds.width - frame.maxX }
        part.frame = frame.integral(for: traitCollection.displayScale)
    }
}

extension CGRect {
    /// The rectangle with its corner on a pixel of the screen.
    fileprivate func integral(for scale: CGFloat) -> CGRect {
        let scale = max(scale, 1)
        return CGRect(x: (minX * scale).rounded() / scale, y: (minY * scale).rounded() / scale, width: width, height: height)
    }
}
