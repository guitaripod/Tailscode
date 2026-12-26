import MidgarCore
import TailscodeCore
import UIKit

/// The voice drawn across the box while a take's words wait for its end: bars rising at the
/// microphone and flowing away from it, toward the leading end, where they fade out. A bar the engine
/// has caught dries into the box's ink; the ones still being heard stay lit in the accent, so the take
/// reads as heard and understood without a word on screen.
///
/// Nothing here is drawn frame by frame. Every bar is a layer with a place of its own on one strip,
/// and the strip slides at the voice's pace in a single animation the system runs, at the display's own
/// rate and whatever this app is busy with. All that is left to say is how tall a bar is as it opens and
/// as it closes, and which have dried (`follow`), which touches the screen once for each bar.
@MainActor
final class DictationRibbon: UIView {
    static let barWidth: CGFloat = 3
    static let gap: CGFloat = 3
    static let maxBarHeight: CGFloat = 30
    static var pitch: CGFloat { barWidth + gap }

    /// Bars laid past the newest, already on their way: were this app held up for half a second they
    /// would come in as a quiet floor, and rise once it caught up, rather than leave a hole.
    private static let ahead = 9
    /// Longer than any take is let run, so the strip never comes to its end.
    private static let longest: TimeInterval = 660
    private static let leadingFade: CGFloat = 36
    private static let trailingFade: CGFloat = 9
    private static let easing = CAMediaTimingFunction(name: .easeOut)

    private enum Ink {
        case dry
        case lit
        case danger
    }

    private struct Moment: Equatable {
        let newest: Int
        let caughtThrough: Int
        let danger: Bool
    }

    private final class Rod {
        let layer = CALayer()
        var number = Int.min
        var height: CGFloat = 0
        var ink = Ink.dry
    }

    private let pane = UIView()
    private let strip = CALayer()
    private let veil = CAGradientLayer()
    private var rods: [Rod] = []
    private var origin: TimeInterval?
    /// How far the voice had come when the strip was last brought up to it, and nothing when it has to be laid
    /// afresh.
    private var drawn: Moment?
    private var room: CGFloat = 0
    /// A voice on its way out keeps the place and the shape it had, whatever the box becomes under it: the
    /// words it gives way to open the box, and what is leaving has no business finding a new seat in it.
    var isLeaving = false {
        didSet {
            if oldValue, !isLeaving { setNeedsLayout() }
        }
    }
    private var colors: (dry: CGColor, lit: CGColor, danger: CGColor) = (
        UIColor.clear.cgColor, UIColor.clear.cgColor, UIColor.clear.cgColor
    )

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        translatesAutoresizingMaskIntoConstraints = false
        alpha = 0
        isHidden = true
        pane.layer.addSublayer(strip)
        pane.layer.mask = veil
        addSubview(pane)
        veil.startPoint = CGPoint(x: 0, y: 0.5)
        veil.endPoint = CGPoint(x: 1, y: 0.5)
        veil.colors = [UIColor.clear, .black, .black, .clear].map(\.cgColor)
        paintInks()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (ribbon: Self, _: UITraitCollection) in
            ribbon.paintInks()
            ribbon.forget()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// How many bars stand across the ribbon at its width.
    private var barCount: Int { DictationWave.count(width: Double(bounds.width), pitch: Double(Self.pitch)) }

    /// Read right to left the microphone is at the left, and so is the voice's newest moment.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isLeaving else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pane.transform = .identity
        pane.frame = bounds
        if effectiveUserInterfaceLayoutDirection == .rightToLeft {
            pane.transform = CGAffineTransform(scaleX: -1, y: 1)
        }
        strip.position = CGPoint(x: bounds.width, y: bounds.midY)
        veil.frame = bounds
        placeVeil(over: nil)
        fitRods()
        CATransaction.commit()
    }

    /// Just the layers for every bar in sight and those on their way, each used again once its bar has left.
    /// Added with the system's own animations off: a layer that gains one dissolves whole into its new self.
    private func fitRods() {
        let wanted = bounds.width > 0 ? barCount + Self.ahead + 1 : 0
        guard rods.count < wanted else { return }
        for _ in rods.count..<wanted {
            let rod = Rod()
            rod.layer.cornerRadius = Self.barWidth / 2
            strip.addSublayer(rod.layer)
            rods.append(rod)
        }
        forget()
    }

    /// Every bar is laid afresh the next time the voice is followed.
    private func forget() {
        drawn = nil
        for rod in rods { rod.number = .min }
    }

    /// Brings the ribbon to what the wave now holds: the strip sliding by the wave's own clock, the bar
    /// that just opened as tall as the voice is in it, the ones that closed as tall as it was, the caught
    /// ones dry.
    ///
    /// Asked as often as the voice is read, and does nothing at all between one bar and the next. Says
    /// whether a bar has opened since it was last asked.
    @discardableResult
    func follow(_ wave: DictationWave, danger: Bool) -> Bool {
        guard !rods.isEmpty, let origin = wave.origin else { return false }
        let now = Moment(newest: wave.newest, caughtThrough: wave.caughtThrough, danger: danger)
        let before = drawn
        guard now != before else { return false }
        drawn = now
        slide(from: origin)
        let oldest = now.newest - barCount, last = now.newest + Self.ahead
        if let before, before.danger == danger, now.newest - before.newest <= Self.ahead {
            if now.newest > before.newest {
                lay(before.newest...now.newest, of: wave, danger: danger)
                lay((before.newest + Self.ahead + 1)...last, of: wave, danger: danger)
            }
            let dried = max(oldest, before.caughtThrough + 1), through = min(now.caughtThrough, now.newest)
            if dried <= through { lay(dried...through, of: wave, danger: danger) }
        } else {
            lay(oldest...last, of: wave, danger: danger)
        }
        return now.newest != before?.newest
    }

    /// The silence before the take is dry, and what is still on its way is lit: it is the voice's next
    /// moment, so a bar needs no new colour as it opens.
    private func lay(_ numbers: ClosedRange<Int>, of wave: DictationWave, danger: Bool) {
        for number in numbers {
            let bar = wave.bar(number)
            let isDry = bar?.caught ?? (number <= wave.newest)
            lay(number, height: bar?.height ?? DictationWave.floor, ink: danger ? .danger : isDry ? .dry : .lit)
        }
    }

    /// Slides the strip so bar `n` comes in at the microphone's end at the moment it opens. One
    /// animation carries it for the whole take.
    private func slide(from origin: TimeInterval) {
        if let standing = self.origin, abs(standing - origin) < 0.001, strip.animation(forKey: "slide") != nil { return }
        self.origin = origin
        let slide = CABasicAnimation(keyPath: "transform.translation.x")
        slide.fromValue = 0
        slide.toValue = -Double(Self.pitch) / DictationWave.pitch * Self.longest
        slide.duration = Self.longest
        slide.beginTime = strip.convertTime(origin, from: nil)
        slide.fillMode = .both
        slide.isRemovedOnCompletion = false
        slide.preferredFrameRateRange = MidgarFrameRate.motion.range()
        strip.add(slide, forKey: "slide")
    }

    private func lay(_ number: Int, height: Double, ink: Ink) {
        let rod = rods[((number % rods.count) + rods.count) % rods.count]
        let tall = max(Self.barWidth, CGFloat(height) * min(bounds.height, Self.maxBarHeight))
        if rod.number != number {
            rod.number = number
            rod.height = tall
            rod.ink = ink
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            rod.layer.removeAllAnimations()
            rod.layer.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: tall)
            rod.layer.position = CGPoint(x: Self.barWidth / 2 + CGFloat(number) * Self.pitch, y: 0)
            rod.layer.backgroundColor = color(ink)
            CATransaction.commit()
            return
        }
        if rod.height != tall { stretch(rod, to: tall, over: 0.12) }
        if rod.ink != ink { paint(rod, ink, over: ink == .dry ? 0.32 : 0.1) }
    }

    private func stretch(_ rod: Rod, to height: CGFloat, over duration: TimeInterval) {
        rod.height = height
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(Self.easing)
        rod.layer.bounds.size.height = height
        CATransaction.commit()
    }

    private func paint(_ rod: Rod, _ ink: Ink, over duration: TimeInterval) {
        rod.ink = ink
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        rod.layer.backgroundColor = color(ink)
        CATransaction.commit()
    }

    /// The voice is over: every bar sinks to the floor and dries while the last words settle.
    func sink() {
        for rod in rods where rod.number != .min {
            stretch(rod, to: Self.barWidth, over: DictationWave.sinkDuration)
            paint(rod, .dry, over: DictationWave.sinkDuration)
        }
    }

    /// Leaves `width` points at the leading end to the words standing there, the bars fading out
    /// before they reach them. Words that need more get it at once, before they can be read through
    /// the bars; room given back is taken at leisure.
    func makeRoom(_ width: CGFloat) {
        guard !isLeaving, abs(width - room) > 0.5 else { return }
        let pace = width > room ? 0.12 : 0.34
        room = width
        placeVeil(over: !isHidden && window != nil ? pace : nil)
    }

    private func placeVeil(over duration: TimeInterval?) {
        guard bounds.width > 0 else { return }
        let wide = Double(bounds.width)
        let start = min(Double(room) / wide, 0.9)
        let locations = [
            start, min(start + Double(Self.leadingFade) / wide, 0.95), max(0.96, 1 - Double(Self.trailingFade) / wide), 1,
        ].map { NSNumber(value: $0) }
        guard veil.locations != locations else { return }
        if let duration {
            let move = CABasicAnimation(keyPath: "locations")
            move.preferredFrameRateRange = MidgarFrameRate.motion.range()
            move.fromValue = veil.presentation()?.locations ?? veil.locations
            move.toValue = locations
            move.duration = duration
            move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            veil.add(move, forKey: "room")
        } else {
            veil.removeAnimation(forKey: "room")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        veil.locations = locations
        CATransaction.commit()
    }

    /// Fades the ribbon in or out; the box's words do the opposite. Out of sight it does nothing at all.
    func setShown(_ shown: Bool, animated: Bool) {
        if shown {
            rest()
            isHidden = false
        }
        let changes = { self.alpha = shown ? 1 : 0 }
        guard animated else {
            changes()
            isHidden = !shown
            if !shown { rest() }
            return
        }
        UIView.animate(
            withDuration: shown ? 0.2 : 0.26, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
            animations: changes
        ) { [weak self] done in
            guard let self, done, !shown, self.alpha == 0 else { return }
            self.isHidden = true
            self.rest()
        }
    }

    private func rest() {
        strip.removeAnimation(forKey: "slide")
        origin = nil
        forget()
    }

    private func color(_ ink: Ink) -> CGColor {
        switch ink {
        case .dry: return colors.dry
        case .lit: return colors.lit
        case .danger: return colors.danger
        }
    }

    private func paintInks() {
        colors = (
            Theme.Color.label.withAlphaComponent(0.78).resolvedColor(with: traitCollection).cgColor,
            Theme.Color.accent.resolvedColor(with: traitCollection).cgColor,
            Theme.Color.danger.resolvedColor(with: traitCollection).cgColor
        )
    }
}
