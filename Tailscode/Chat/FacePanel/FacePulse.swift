import MidgarCore
import TailscodeCore
import UIKit

/// The turn as something to run a finger along: a bar for every step the agent took, in the colour of that kind of
/// work and as tall as there was of it, the last one breathing while the agent is still on it. Where there is room each
/// bar says its kind with a sign as well. A finger picks a step out and it stays picked, so whoever shows its words can
/// be pressed to go there.
@MainActor
final class FacePulse: UIControl {
    /// The step picked out, or none.
    var onPick: ((TurnPulse.Beat?) -> Void)?
    private(set) var picked: TurnPulse.Beat?

    private var pulse: TurnPulse?
    private var face: NeuralFace?
    fileprivate var bars: [CALayer] = []
    private var signs: [UIImageView] = []

    static let height: CGFloat = 58
    private static let widest: CGFloat = 64
    /// The narrowest bar a sign is read on, and the floor such a bar stands on.
    private static let signed: CGFloat = 24
    private static let sign = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        accessibilityLabel = String(localized: "Steps")
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (view: FacePulse, _) in
            view.paint()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: Self.height) }

    func show(_ next: TurnPulse?, face: NeuralFace?) {
        guard next != pulse || face != self.face else { return }
        let grew = pulse != nil && next?.beats.count != pulse?.beats.count
        pulse = next
        self.face = face
        let count = next?.beats.count ?? 0
        while bars.count > count {
            bars.removeLast().removeFromSuperlayer()
        }
        while bars.count < count {
            let bar = CALayer()
            bar.cornerCurve = .continuous
            bar.anchorPoint = CGPoint(x: 0.5, y: 1)
            layer.insertSublayer(bar, at: UInt32(bars.count))
            bars.append(bar)
        }
        if let held = picked { picked = next?.beats.first { $0.id == held.id } }
        place(moving: grew && window != nil && !UIAccessibility.isReduceMotionEnabled)
        paint()
        breathe()
        onPick?(picked)
    }

    /// The bars swell the last of the way up, first step first, inside the time the card takes to land.
    func rise() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let start = layer.convertTime(CACurrentMediaTime(), from: nil)
        for (index, bar) in bars.enumerated() {
            let rise = CASpringAnimation(perceptualDuration: 0.28, bounce: 0.16)
            rise.keyPath = "transform.scale.y"
            rise.fromValue = 0.45
            rise.toValue = 1
            rise.beginTime = start + 0.02 + 0.09 * Double(index) / Double(max(1, bars.count))
            rise.fillMode = .backwards
            rise.duration = rise.settlingDuration
            rise.preferredFrameRateRange = MidgarFrameRate.motion.range()
            bar.add(rise, forKey: "rise")
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        place(moving: false)
    }

    /// The room each bar has with the air after it. A turn of few steps begins at the leading edge, where its words do.
    private var pitch: CGFloat {
        guard !bars.isEmpty else { return 0 }
        return min(Self.widest, (bounds.width + gap) / CGFloat(bars.count))
    }

    private var gap: CGFloat { bars.count > 24 ? 2 : bars.count > 12 ? 3 : 5 }
    private var isSigned: Bool { pitch - gap >= Self.signed }

    /// Where the bar at `index` begins: the row runs the way the language does.
    private func start(of index: Int) -> CGFloat {
        let lead = pitch * CGFloat(index)
        return effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.width - lead - (pitch - gap) : lead
    }

    private func place(moving: Bool) {
        guard let pulse, bounds.width > 0 else { return }
        let across = max(2, pitch - gap)
        let floor: CGFloat = isSigned ? Self.signed : 6
        let changed = matchSigns()
        CATransaction.begin()
        CATransaction.setDisableActions(!moving)
        for (index, (bar, beat)) in zip(bars, pulse.beats).enumerated() {
            let height = floor + (bounds.height - floor) * CGFloat(beat.reach)
            let start = start(of: index)
            bar.bounds = CGRect(x: 0, y: 0, width: across, height: height)
            bar.position = CGPoint(x: start + across / 2, y: bounds.height)
            bar.cornerRadius = min(across / 2, 8)
            if isSigned { signs[index].frame = CGRect(x: start, y: bounds.height - Self.signed, width: across, height: Self.signed) }
        }
        CATransaction.commit()
        if changed { paint() }
    }

    /// One sign to a bar where a bar has room for one, and none at all where it has not: a long turn would make a view
    /// a step for nobody. Says whether there are more or fewer now.
    private func matchSigns() -> Bool {
        let count = isSigned ? bars.count : 0
        guard signs.count != count else { return false }
        while signs.count > count { signs.removeLast().removeFromSuperview() }
        while signs.count < count {
            let sign = UIImageView()
            sign.contentMode = .center
            sign.preferredSymbolConfiguration = Self.sign
            addSubview(sign)
            signs.append(sign)
        }
        return true
    }

    private func paint() {
        guard let pulse, let face else { return }
        let palette = BrainPalette.palette(for: traitCollection)
        let ink = BrainInk(palette: palette, face: face)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.14)
        for (index, (bar, beat)) in zip(bars, pulse.beats).enumerated() {
            let glow = ink.color(for: beat.tone, zone: beat.zone)
            let color = palette.isDark ? glow : Self.pigment(of: beat, in: palette) ?? glow
            let stands = picked == nil || beat.id == picked?.id
            bar.backgroundColor = color.cgColor
            bar.opacity = stands ? 1 : 0.38
            guard signs.indices.contains(index) else { continue }
            signs[index].image = UIImage(systemName: Self.symbol(of: beat))
            signs[index].tintColor = Self.isPale(color) ? .black.withAlphaComponent(0.72) : .white
            signs[index].alpha = stands ? 1 : 0.55
        }
        CATransaction.commit()
        accessibilityValue = picked.map(Self.spoken) ?? pulse.summary
    }

    /// The colour of a kind of work on a light page. `BrainInk` lifts its colours to glow on the head's dark dome, which
    /// on a light card reads as a control switched off.
    private static func pigment(of beat: TurnPulse.Beat, in palette: Palette) -> UIColor? {
        switch beat.tone {
        case .live: return UIColor(hex: palette.accent)
        case .attention: return UIColor(hex: palette.warn)
        case .danger: return UIColor(hex: palette.danger)
        case .quiet: return UIColor(hex: palette.textDim)
        case .zone: break
        }
        switch beat.zone {
        case .think: return UIColor(hex: palette.text)?.withAlphaComponent(0.8)
        case .sense: return UIColor(hex: palette.info)
        case .act: return UIColor(hex: palette.accent)
        case .shell: return UIColor(hex: palette.special)
        case .delegate: return UIColor(hex: palette.textDim)
        case .say: return Contrast.blend(palette.accent, palette.info, 0.45).flatMap(UIColor.init(hex:))
        }
    }

    private static func symbol(of beat: TurnPulse.Beat) -> String {
        switch beat.tone {
        case .attention: return "hand.raised.fill"
        case .danger: return "xmark"
        case .live, .zone, .quiet: break
        }
        switch beat.zone {
        case .think: return "brain"
        case .sense: return "magnifyingglass"
        case .act: return "pencil"
        case .shell: return "terminal"
        case .delegate: return "person.2.fill"
        case .say: return "text.bubble"
        }
    }

    private static func isPale(_ color: UIColor) -> Bool {
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        color.getRed(&red, green: &green, blue: &blue, alpha: nil)
        return 0.299 * red + 0.587 * green + 0.114 * blue > 0.55
    }

    private static func spoken(_ beat: TurnPulse.Beat) -> String {
        [beat.title, beat.detail, beat.tally].compactMap { $0 }.joined(separator: ", ")
    }

    /// The step the agent is on comes and goes for as long as it lasts.
    private func breathe() {
        for (index, bar) in bars.enumerated() {
            let isLive = pulse?.beats[index].tone == .live && !UIAccessibility.isReduceMotionEnabled
            if !isLive { bar.removeAnimation(forKey: "breath") }
            guard isLive, bar.animation(forKey: "breath") == nil else { continue }
            let breath = CABasicAnimation(keyPath: "transform.scale.y")
            breath.fromValue = 1
            breath.toValue = (pulse?.beats[index].reach ?? 0) > 0.4 ? 0.72 : 1.4
            breath.duration = 0.75
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breath.preferredFrameRateRange = MidgarFrameRate.ambient.range()
            bar.add(breath, forKey: "breath")
        }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        slide(to: touch.location(in: self).x)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        slide(to: touch.location(in: self).x)
        return true
    }

    /// Picks out the step at `x`.
    func slide(to x: CGFloat) {
        guard let pulse, !pulse.beats.isEmpty, bounds.width > 0 else { return }
        let lead = effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.width - x : x
        pick(min(pulse.beats.count - 1, max(0, Int(lead / pitch))))
    }

    /// Nothing is picked out any more.
    func unpick() {
        guard picked != nil else { return }
        picked = nil
        paint()
        onPick?(nil)
    }

    private func pick(_ index: Int) {
        guard let beat = pulse?.beats[index], beat.id != picked?.id else { return }
        picked = beat
        Theme.Haptics.notch()
        paint()
        onPick?(beat)
    }

    private func step(by offset: Int) {
        guard let beats = pulse?.beats, !beats.isEmpty else { return }
        let at = picked.flatMap { held in beats.firstIndex { $0.id == held.id } }
        pick(min(beats.count - 1, max(0, at.map { $0 + offset } ?? (offset > 0 ? 0 : beats.count - 1))))
    }

    override func accessibilityIncrement() { step(by: 1) }
    override func accessibilityDecrement() { step(by: -1) }
}

#if DEBUG
    extension FacePulse {
        var stagedBars: [CALayer] { Array(bars.prefix(3) + bars.suffix(1)) }
    }
#endif
