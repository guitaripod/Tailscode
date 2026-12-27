import TailscodeCore
import UIKit

/// The effort ladder as something to play: a bar for every level, cold to hot and each taller than the last, lit up to
/// the one in force in that level's heat. A tap takes a level; a finger that slides tries each one on and takes the
/// one it lifts from.
@MainActor
final class FaceLadder: UIControl {
    var onSet: ((String?) -> Void)?
    /// The level under the finger, or the one in force, so whoever shows its meaning can follow.
    var onTry: ((EffortRung?) -> Void)?

    @MainActor
    private struct Column {
        let bar = UIView()
        let word = UILabel()
    }

    private var rungs: [EffortRung] = []
    private var columns: [Column] = []
    private var options: [String] = []
    private var chosen: String?
    private var tried: Int?

    private static let tallest: CGFloat = 50
    private static let shortest: CGFloat = 12
    private static let widestBar: CGFloat = 40
    private static let gap: CGFloat = 5
    private static let wordHeight: CGFloat = 15

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = String(localized: "Effort")
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: FaceLadder, _) in
            view.paint()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.tallest + Self.gap + Self.wordHeight)
    }

    func show(options: [String], model: String?, effort: String?) {
        let level = ModelEffort.surviving(effort, options: options)
        let next = Array(ModelDial.rungs(options: options, model: model).reversed())
        guard next != rungs || level != chosen else { return }
        chosen = level
        self.options = options
        if next.map(\.id) != rungs.map(\.id) { build(next.count) }
        rungs = next
        for (rung, column) in zip(rungs, columns) { column.word.text = Self.word(rung) }
        setNeedsLayout()
        paint()
        guard tried == nil else { return }
        onTry?(rung(chosen))
    }

    private func build(_ count: Int) {
        subviews.forEach { $0.removeFromSuperview() }
        columns = (0..<count).map { _ in Column() }
        for column in columns {
            column.bar.layer.cornerCurve = .continuous
            column.word.font = .systemFont(ofSize: 11, weight: .medium)
            column.word.textAlignment = .center
            column.word.adjustsFontSizeToFitWidth = true
            column.word.minimumScaleFactor = 0.7
            for part in [column.bar, column.word] {
                part.isUserInteractionEnabled = false
                addSubview(part)
            }
        }
    }

    private static func word(_ rung: EffortRung) -> String {
        if rung.level == nil { return String(localized: "server") }
        return rung.isPower ? String(Ultracode.menuTitle.lowercased().prefix(5)) : rung.title
    }

    private func rung(_ level: String?) -> EffortRung? { rungs.first { $0.level == level } }

    private var at: Int? { tried ?? rungs.firstIndex { $0.level == chosen } }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !columns.isEmpty else { return }
        let width = bounds.width / CGFloat(columns.count)
        let floor = bounds.height - Self.wordHeight - Self.gap
        let step = (Self.tallest - Self.shortest) / CGFloat(max(1, columns.count - 1))
        for (index, column) in columns.enumerated() {
            let height = Self.shortest + step * CGFloat(index)
            let isDot = rungs[index].isServer
            let across = isDot ? Self.shortest : min(Self.widestBar, width - 6)
            let x = width * CGFloat(index)
            column.bar.frame = CGRect(x: x + (width - across) / 2, y: floor - height, width: across, height: isDot ? across : height)
            column.bar.layer.cornerRadius = min(9, column.bar.bounds.height / 2)
            column.word.frame = CGRect(x: x + 1, y: bounds.height - Self.wordHeight, width: width - 2, height: Self.wordHeight)
        }
    }

    /// Every bar up to the level in force in that level's heat; ultracode in its rainbow; and where the server
    /// decides, its own dot and nothing else.
    private func paint() {
        guard let at, rungs.indices.contains(at) else {
            columns.forEach { $0.bar.backgroundColor = Self.dark }
            return
        }
        let rung = rungs[at]
        for (index, column) in columns.enumerated() {
            let lit = !rung.isServer && index <= at && !rungs[index].isServer
            let heat = rung.isPower
                ? Theme.Color.modelRainbowLetter(index, of: columns.count)
                : rung.level.flatMap(Theme.Color.modelEffort) ?? FaceGlass.quiet
            column.bar.backgroundColor = lit ? heat : index == at ? FaceGlass.quiet : Self.dark
            column.bar.alpha = lit && index < at ? 0.5 + 0.35 * CGFloat(index) / CGFloat(max(1, at)) : 1
            column.word.textColor = index == at ? Theme.Color.onGlass : FaceGlass.quiet
            column.word.font = .systemFont(ofSize: 11, weight: index == at ? .bold : .medium)
        }
        accessibilityValue = rung.title
        accessibilityHint = rung.caption
    }

    private static let dark = UIColor.label.withAlphaComponent(0.13)

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        slide(to: touch.location(in: self).x)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        slide(to: touch.location(in: self).x)
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) { settle() }
    override func cancelTracking(with event: UIEvent?) { letGo() }

    /// Tries on the level at `x` without taking it.
    func slide(to x: CGFloat) {
        guard !columns.isEmpty, bounds.width > 0 else { return }
        let index = min(columns.count - 1, max(0, Int(x / (bounds.width / CGFloat(columns.count)))))
        guard index != at else {
            tried = index
            return
        }
        tried = index
        Theme.Haptics.notch()
        UIView.animate(withDuration: 0.16, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) { self.paint() }
        onTry?(rungs[index])
    }

    /// Takes the level being tried on.
    func settle() {
        guard let tried, rungs.indices.contains(tried) else { return }
        self.tried = nil
        take(rungs[tried].level)
    }

    /// Puts the level in force back.
    func letGo() {
        guard tried != nil else { return }
        tried = nil
        paint()
        onTry?(rung(chosen))
    }

    private func take(_ level: String?) {
        guard level != chosen else { return onTry?(rung(chosen)) ?? () }
        chosen = level
        paint()
        onTry?(rung(level))
        onSet?(level)
    }

    override func accessibilityIncrement() { take(ModelDial.step(chosen, by: 1, options: options)) }
    override func accessibilityDecrement() { take(ModelDial.step(chosen, by: -1, options: options)) }
}
