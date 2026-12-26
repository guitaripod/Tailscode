import MidgarCore
import TailscodeCore
import UIKit

/// The switch that hands the writing to the GPU, built to feel like the thing it turns on.
///
/// Off, it is cold brushed steel with Classic's name stamped in it. Thrown, the knob springs over
/// and the steel heats behind it into the theme's own molten accent, sparks fly where the knob
/// lands, and METAL drops into the track a letter at a time, each one soft and high before it
/// settles sharp, which is what Metal Chat does to the words of an answer. Thrown back, the heat
/// drains after the knob, the letters fall out and the steel lets off steam. A drag carries the
/// knob under the finger and heats the track as far as it has gone; a tap throws it.
///
/// Reduce Motion keeps the change of state and drops every flourish: no sparks, no steam, no light
/// flowing through the metal, and a slide that does not bounce.
@MainActor
final class MetalChatSwitch: UIControl {
    private(set) var isOn = false
    private var progress: CGFloat = 0
    private var flourish = 0
    private var drag: Drag?

    private let track = UIView()
    private let steel = Gradient()
    private let brush = CAReplicatorLayer()
    private let brushLine = CALayer()
    private let heat = UIView()
    private let lava = Gradient()
    private let shine = Gradient()
    private let flash = UIView()
    private let letters: [UILabel]
    private let classic = UILabel()
    private let halo = Gradient()
    private let knob = UIView()
    private let metal = Gradient()
    private let glyph = UIImageView()
    private let sparks = CAEmitterLayer()
    private let steam = CAEmitterLayer()

    private static let inset: CGFloat = 5
    private static let shineWidth: CGFloat = 54
    private static let letterFont = UIFont.systemFont(ofSize: 26, weight: .black, width: .expanded)
    private static let accessibilityTwin = UISwitch()

    private struct Drag {
        let startProgress: CGFloat
        var moved = true
    }

    private lazy var slide = UIPanGestureRecognizer(target: self, action: #selector(slid))

    private final class Gradient: UIView {
        override class var layerClass: AnyClass { CAGradientLayer.self }
        var gradient: CAGradientLayer { unsafeDowncast(layer, to: CAGradientLayer.self) }
    }

    override init(frame: CGRect) {
        letters = MetalChatWords.name.split(separator: " ").first.map { word in
            word.uppercased().map { character in
                let label = UILabel()
                label.text = String(character)
                label.font = Self.letterFont
                label.textColor = .white
                label.textAlignment = .center
                label.alpha = 0
                return label
            }
        } ?? []
        super.init(frame: frame)
        build()
        restyle()
        refreshAccessibility()
        slide.delegate = self
        addGestureRecognizer(slide)
        answersPointer(cornerRadius: intrinsicContentSize.height / 2)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (control: MetalChatSwitch, _) in
            control.restyle()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(reduceMotionChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: 252, height: 68) }

    override var isEnabled: Bool {
        didSet {
            alpha = isEnabled ? 1 : 0.45
            refreshAccessibility()
        }
    }

    private var diameter: CGFloat { bounds.height - Self.inset * 2 }
    private var travel: CGFloat { max(1, bounds.width - Self.inset * 2 - diameter) }
    private var stillness: Bool { UIAccessibility.isReduceMotionEnabled }

    private func build() {
        clipsToBounds = false
        [track, heat, lava, shine, flash, steel, halo, knob, metal, glyph, classic].forEach {
            $0.isUserInteractionEnabled = false
        }
        letters.forEach { $0.isUserInteractionEnabled = false }

        track.clipsToBounds = true
        track.layer.cornerCurve = .continuous
        track.layer.borderWidth = 1
        addSubview(track)

        steel.gradient.startPoint = CGPoint(x: 0.5, y: 0)
        steel.gradient.endPoint = CGPoint(x: 0.5, y: 1)
        track.addSubview(steel)
        brushLine.frame = CGRect(x: 0, y: 0, width: 4000, height: 0.5)
        brush.addSublayer(brushLine)
        steel.layer.addSublayer(brush)

        classic.text = StreamRenderer.classic.title.uppercased()
        classic.textAlignment = .center
        classic.adjustsFontSizeToFitWidth = true
        classic.minimumScaleFactor = 0.5
        classic.font = UIFont.systemFont(ofSize: 15, weight: .heavy, width: .expanded)
        track.addSubview(classic)

        heat.clipsToBounds = true
        heat.layer.cornerCurve = .continuous
        heat.alpha = 0
        track.addSubview(heat)
        lava.gradient.startPoint = CGPoint(x: 0, y: 0.5)
        lava.gradient.endPoint = CGPoint(x: 1, y: 0.5)
        lava.gradient.locations = (0...6).map { NSNumber(value: Double($0) / 6) }
        heat.addSubview(lava)
        shine.gradient.startPoint = CGPoint(x: 0, y: 0.5)
        shine.gradient.endPoint = CGPoint(x: 1, y: 0.5)
        shine.gradient.colors = [
            UIColor.white.withAlphaComponent(0).cgColor, UIColor.white.withAlphaComponent(0.5).cgColor,
            UIColor.white.withAlphaComponent(0).cgColor,
        ]
        heat.addSubview(shine)
        flash.backgroundColor = .white
        flash.alpha = 0
        heat.addSubview(flash)

        for letter in letters {
            letter.layer.shadowColor = UIColor.black.cgColor
            letter.layer.shadowOpacity = 0.28
            letter.layer.shadowRadius = 3
            letter.layer.shadowOffset = CGSize(width: 0, height: 1)
            track.addSubview(letter)
        }

        halo.gradient.type = .radial
        halo.gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.gradient.endPoint = CGPoint(x: 1, y: 1)
        halo.alpha = 0
        addSubview(halo)

        knob.layer.shadowColor = UIColor.black.cgColor
        knob.layer.shadowOpacity = 0.3
        knob.layer.shadowRadius = 3
        knob.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(knob)
        metal.gradient.type = .conic
        metal.gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        metal.gradient.endPoint = CGPoint(x: 0.5, y: 0)
        metal.gradient.colors = Self.brushedAluminium
        metal.clipsToBounds = true
        metal.layer.borderWidth = 0.5
        metal.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
        knob.addSubview(metal)
        glyph.contentMode = .center
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 19, weight: .bold)
        glyph.image = UIImage(systemName: Self.symbol(on: false))
        knob.addSubview(glyph)

        sparks.birthRate = 0
        layer.addSublayer(sparks)
        steam.birthRate = 0
        layer.insertSublayer(steam, at: 0)
        sparks.emitterShape = .circle
        sparks.emitterMode = .outline
        steam.emitterShape = .line
    }

    private static let brushedAluminium: [CGColor] = [
        0xFAFBFC, 0xC2C7CE, 0xEDEFF2, 0xA7ACB4, 0xFAFBFC, 0xC2C7CE, 0xEDEFF2, 0xA7ACB4, 0xFAFBFC,
    ].map { rgb($0).cgColor }

    private static func rgb(_ hex: Int, alpha: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    private static func symbol(on: Bool) -> String { on ? "sparkles" : "textformat" }

    /// Every colour the switch wears, read again whenever the theme or the appearance changes:
    /// the heat is the theme's own accent running into its special colour, so a switch thrown under
    /// one theme glows in that theme's light rather than a colour of its own. The molten gradient is
    /// twice the track's width and repeats once across it, so sliding it one track-width along is a
    /// loop with no seam.
    private func restyle() {
        let dark = traitCollection.userInterfaceStyle == .dark
        let accent = Theme.Color.accent.resolvedColor(with: traitCollection)
        let special = Theme.Color.special.resolvedColor(with: traitCollection)
        let molten = Self.blend(accent, special, 0.7)
        let hot = Self.blend(accent, .white, 0.28)

        steel.gradient.colors = (dark ? [0x434750, 0x22252A] : [0xE6E9ED, 0xBFC4CB]).map {
            Self.rgb($0).cgColor
        }
        brushLine.backgroundColor = (dark ? UIColor.white.withAlphaComponent(0.06) : UIColor.black.withAlphaComponent(0.035)).cgColor
        track.layer.borderColor = (dark ? UIColor.white.withAlphaComponent(0.1) : UIColor.black.withAlphaComponent(0.1)).cgColor
        classic.textColor = dark ? Self.rgb(0x8C929C) : Self.rgb(0x6A707A)
        lava.gradient.colors = [accent, molten, hot, accent, molten, hot, accent].map(\.cgColor)
        halo.gradient.colors = [accent.withAlphaComponent(0.75).cgColor, accent.withAlphaComponent(0).cgColor]
        glyph.tintColor = isOn ? accent : Self.rgb(0x5A606A)
        sparks.emitterCells = sparkCells(accent: accent)
        steam.emitterCells = [steamCell(dark: dark)]
    }

    private static func blend(_ a: UIColor, _ b: UIColor, _ share: CGFloat) -> UIColor {
        var (ar, ag, ab, aa): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (br, bg, bb, ba): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&ar, green: &ag, blue: &ab, alpha: &aa)
        b.getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return UIColor(
            red: ar + (br - ar) * share, green: ag + (bg - ag) * share, blue: ab + (bb - ab) * share,
            alpha: aa + (ba - aa) * share)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = bounds.height / 2
        track.frame = bounds
        track.layer.cornerRadius = radius
        steel.frame = track.bounds
        brush.frame = steel.bounds
        brush.instanceCount = Int(bounds.height / 2)
        brush.instanceTransform = CATransform3DMakeTranslation(0, 2, 0)
        heat.layer.cornerRadius = radius
        lava.frame = CGRect(x: 0, y: 0, width: bounds.width * 2, height: bounds.height)
        shine.frame = CGRect(x: -Self.shineWidth, y: 0, width: Self.shineWidth, height: bounds.height)
        let lead = diameter + Self.inset * 2 + 6
        classic.frame = CGRect(x: lead, y: 0, width: bounds.width - lead - radius * 0.6, height: bounds.height)
        layoutLetters()
        knob.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        knob.layer.shadowPath = UIBezierPath(ovalIn: knob.bounds).cgPath
        metal.frame = knob.bounds
        metal.layer.cornerRadius = diameter / 2
        glyph.frame = knob.bounds
        halo.bounds = CGRect(x: 0, y: 0, width: diameter * 2.4, height: diameter * 2.4)
        sparks.frame = bounds
        steam.frame = bounds
        place(progress)
    }

    /// METAL set across the part of the track the knob leaves behind when it is on, each letter its
    /// own view so each can land on its own.
    private func layoutLetters() {
        let radius = bounds.height / 2
        let area = CGRect(
            x: radius * 0.55, y: 0,
            width: bounds.width - diameter - Self.inset * 2 - radius * 0.55, height: bounds.height)
        let widths = letters.map { ceil($0.intrinsicContentSize.width) }
        let spacing: CGFloat = 2
        let total = widths.reduce(0, +) + spacing * CGFloat(max(0, letters.count - 1))
        let fit = min(1, area.width / max(total, 1))
        var x = area.midX - total * fit / 2
        for (letter, width) in zip(letters, widths) {
            letter.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            letter.center = CGPoint(x: x + width * fit / 2, y: bounds.midY)
            x += (width + spacing) * fit
        }
    }

    /// Puts the knob at `progress` of its travel and everything that follows it: the heat reaches
    /// to the knob's trailing edge, the glow sits under it, and both are as bright as the knob is
    /// far along. Values past either end are a finger pulling against the stop.
    private func place(_ progress: CGFloat) {
        let x = Self.inset + diameter / 2 + travel * progress
        let centre = CGPoint(x: x, y: bounds.midY)
        knob.center = centre
        halo.center = centre
        heat.frame = CGRect(
            x: 0, y: 0, width: min(bounds.width, max(0, x + diameter / 2 + Self.inset)),
            height: bounds.height)
        let lit = min(1, max(0, progress))
        heat.alpha = min(1, lit * 3)
        halo.alpha = lit
        if drag?.moved == true {
            classic.alpha = max(0, 1 - lit * 2)
            for letter in letters {
                letter.alpha = isOn ? max(0, lit * 2 - 1) : 0
            }
        }
    }

    func setOn(_ on: Bool, animated: Bool) {
        guard on != isOn else { return }
        isOn = on
        flourish += 1
        refreshAccessibility()
        if animated {
            throwKnob(velocity: 0)
        } else {
            rest()
        }
    }

    /// The state with no performance: where a screen opens on it, or where a throw is interrupted.
    private func rest() {
        progress = isOn ? 1 : 0
        place(progress)
        classic.alpha = isOn ? 0 : 1
        for letter in letters {
            letter.transform = .identity
            letter.alpha = isOn ? 1 : 0
        }
        glyph.image = UIImage(systemName: Self.symbol(on: isOn))
        glyph.tintColor = isOn ? Theme.Color.accent.resolvedColor(with: traitCollection) : Self.rgb(0x5A606A)
        ambient()
    }

    private func commit(_ on: Bool, velocity: CGFloat) {
        guard on != isOn else {
            settleBack()
            return
        }
        isOn = on
        flourish += 1
        refreshAccessibility()
        sendActions(for: .valueChanged)
        throwKnob(velocity: velocity)
    }

    /// A drag that ended where it began: the knob goes home and the letters it uncovered come back,
    /// with no fanfare, because nothing changed.
    private func settleBack() {
        progress = isOn ? 1 : 0
        UIView.animate(
            withDuration: 0.4, delay: 0, usingSpringWithDamping: stillness ? 1 : 0.8,
            initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.place(self.progress)
            self.classic.alpha = self.isOn ? 0 : 1
            for letter in self.letters { letter.alpha = self.isOn ? 1 : 0 }
        }
    }

    private func throwKnob(velocity: CGFloat) {
        let from = progress
        progress = isOn ? 1 : 0
        let distance = max(0.001, abs(progress - from) * travel)
        let springVelocity = min(12, abs(velocity) / distance)
        let generation = flourish
        stopAmbient()
        UIView.animate(
            withDuration: stillness ? 0.25 : 0.62, delay: 0,
            usingSpringWithDamping: stillness ? 1 : (isOn ? 0.56 : 0.8),
            initialSpringVelocity: stillness ? 0 : springVelocity,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.place(self.progress)
        }
        let accent = Theme.Color.accent.resolvedColor(with: traitCollection)
        let image = UIImage(systemName: Self.symbol(on: isOn)) ?? UIImage()
        if stillness {
            glyph.image = image
        } else {
            glyph.setSymbolImage(image, contentTransition: .replace.downUp)
        }
        UIView.animate(withDuration: 0.3) {
            self.glyph.tintColor = self.isOn ? accent : Self.rgb(0x5A606A)
        }
        if isOn {
            ignite(generation)
        } else {
            quench(generation)
        }
    }

    /// Turning on: the knob lands with a blow, the metal flashes white where it is hottest, sparks
    /// fly off the knob, and METAL types itself into the heat one letter and one tick at a time.
    private func ignite(_ generation: Int) {
        UIView.animate(withDuration: 0.15) { self.classic.alpha = 0 }
        let still = stillness
        for letter in letters where letter.alpha < 0.01 {
            letter.transform = still ? .identity : CGAffineTransform(translationX: 0, y: -15).scaledBy(x: 1.4, y: 1.4)
        }
        let landing: TimeInterval = still ? 0 : 0.17
        after(landing, generation) { [weak self] in
            guard let self else { return }
            HapticEngine.shared.play(.received)
            guard !still else { return }
            self.burst()
            self.flash.alpha = 0.55
            UIView.animate(withDuration: 0.45, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.flash.alpha = 0
            }
        }
        for (index, letter) in letters.enumerated() {
            let delay = still ? 0 : 0.2 + Double(index) * 0.065
            UIView.animate(
                withDuration: still ? 0.25 : 0.46, delay: delay, usingSpringWithDamping: 0.52,
                initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                letter.alpha = 1
                letter.transform = .identity
            }
            guard !still else { continue }
            after(delay + 0.11, generation) { HapticEngine.shared.play(.notch) }
        }
        after(still ? 0.3 : 0.75, generation) { [weak self] in self?.ambient() }
    }

    /// Turning off: the heat drains after the knob, the letters drop out of the track last to
    /// first, the steel lets off a breath of steam, and Classic's name comes back up.
    private func quench(_ generation: Int) {
        HapticEngine.shared.play(.listenEnd)
        let still = stillness
        for (index, letter) in letters.reversed().enumerated() {
            let tilt = CGFloat(index % 2 == 0 ? 0.22 : -0.18)
            UIView.animate(
                withDuration: still ? 0.2 : 0.24, delay: still ? 0 : Double(index) * 0.025,
                options: [.curveEaseIn, .allowUserInteraction, .beginFromCurrentState]
            ) {
                letter.alpha = 0
                if !still {
                    letter.transform = CGAffineTransform(translationX: 0, y: 14).rotated(by: tilt)
                }
            }
        }
        UIView.animate(withDuration: 0.3, delay: still ? 0 : 0.26, options: [.allowUserInteraction]) {
            self.classic.alpha = 1
        }
        guard !still else { return }
        after(0.08, generation) { [weak self] in self?.puff() }
    }

    private func burst() {
        sparks.emitterPosition = knob.center
        sparks.emitterSize = CGSize(width: diameter, height: diameter)
        sparks.beginTime = CACurrentMediaTime()
        sparks.birthRate = 1
        let generation = flourish
        after(0.05, generation, always: true) { [weak self] in self?.sparks.birthRate = 0 }
    }

    /// Steam rises from just inside the track's top edge and is drawn beneath the track, so what
    /// shows is only the breath escaping above the metal, never a cloud sitting on its face.
    private func puff() {
        steam.emitterPosition = CGPoint(x: bounds.midX, y: 3)
        steam.emitterSize = CGSize(width: bounds.width * 0.78, height: 1)
        steam.beginTime = CACurrentMediaTime()
        steam.birthRate = 1
        after(0.32, flourish, always: true) { [weak self] in self?.steam.birthRate = 0 }
    }

    /// Runs `work` after `delay` unless the switch has been thrown again since, so a flurry of taps
    /// never leaves an old performance's letters landing in a new state. `always` is for the steps
    /// that only tidy up and must happen whatever came after.
    private func after(
        _ delay: TimeInterval, _ generation: Int, always: Bool = false,
        _ work: @escaping @MainActor () -> Void
    ) {
        Task { @MainActor [weak self] in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let self, always || self.flourish == generation else { return }
            work()
        }
    }

    private func sparkCells(accent: UIColor) -> [CAEmitterCell] {
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        let image = Self.dot(scale: scale)
        func cell(_ colour: UIColor, rate: Float, speed: CGFloat) -> CAEmitterCell {
            let cell = CAEmitterCell()
            cell.contents = image
            cell.contentsScale = scale
            cell.color = colour.cgColor
            cell.birthRate = rate
            cell.lifetime = 0.6
            cell.lifetimeRange = 0.25
            cell.velocity = speed
            cell.velocityRange = speed * 0.55
            cell.emissionRange = .pi * 2
            cell.yAcceleration = 420
            cell.scale = 0.6
            cell.scaleRange = 0.3
            cell.scaleSpeed = -0.7
            cell.alphaSpeed = -1.3
            return cell
        }
        return [cell(accent, rate: 560, speed: 190), cell(.white, rate: 260, speed: 130)]
    }

    private func steamCell(dark: Bool) -> CAEmitterCell {
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        let cell = CAEmitterCell()
        cell.contents = Self.dot(scale: scale)
        cell.contentsScale = scale
        cell.color = (dark ? UIColor.white.withAlphaComponent(0.5) : Self.rgb(0x8A9099, alpha: 0.55)).cgColor
        cell.birthRate = 110
        cell.lifetime = 0.95
        cell.lifetimeRange = 0.3
        cell.velocity = 46
        cell.velocityRange = 20
        cell.emissionLongitude = -.pi / 2
        cell.emissionRange = 0.45
        cell.yAcceleration = -50
        cell.scale = 0.7
        cell.scaleRange = 0.3
        cell.scaleSpeed = 1.8
        cell.alphaSpeed = -0.55
        cell.spinRange = 1.2
        return cell
    }

    private static func dot(scale: CGFloat) -> CGImage? {
        let side: CGFloat = 12
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let centre = CGPoint(x: side / 2, y: side / 2)
            let colours = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: nil, colors: colours, locations: [0.2, 1]) else { return }
            context.cgContext.drawRadialGradient(
                gradient, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: side / 2,
                options: [])
        }.cgImage
    }

    /// What keeps moving while the switch is on: light flowing through the molten metal, a
    /// specular glint sweeping along it now and then, and the knob's glow breathing. Only on a
    /// screen, only on, and never under Reduce Motion.
    private func ambient() {
        stopAmbient()
        guard isOn, window != nil, !stillness, bounds.width > 0 else { return }
        let flow = CABasicAnimation(keyPath: "transform.translation.x")
        flow.preferredFrameRateRange = MidgarFrameRate.drift.range()
        flow.fromValue = 0
        flow.toValue = -bounds.width
        flow.duration = 2.6
        flow.repeatCount = .infinity
        flow.isRemovedOnCompletion = false
        lava.layer.add(flow, forKey: "flow")

        let sweep = CABasicAnimation(keyPath: "transform.translation.x")
        sweep.fromValue = 0
        sweep.toValue = bounds.width + Self.shineWidth * 2
        sweep.duration = 0.9
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        let glint = CAAnimationGroup()
        glint.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        glint.animations = [sweep]
        glint.duration = 3.2
        glint.repeatCount = .infinity
        glint.isRemovedOnCompletion = false
        shine.layer.add(glint, forKey: "glint")

        let breath = CABasicAnimation(keyPath: "transform.scale")
        breath.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        breath.fromValue = 0.88
        breath.toValue = 1.1
        breath.duration = 1.25
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.isRemovedOnCompletion = false
        halo.layer.add(breath, forKey: "breath")
    }

    private func stopAmbient() {
        lava.layer.removeAnimation(forKey: "flow")
        shine.layer.removeAnimation(forKey: "glint")
        halo.layer.removeAnimation(forKey: "breath")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopAmbient() } else { ambient() }
    }

    @objc private func reduceMotionChanged() {
        flourish += 1
        rest()
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        grip(true)
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        grip(false)
        guard drag == nil else { return }
        commit(!isOn, velocity: 0)
    }

    override func cancelTracking(with event: UIEvent?) {
        guard drag == nil else { return }
        grip(false)
    }

    /// The knob follows a horizontal drag from its own recognizer rather than from the control's
    /// touch tracking, because a recognizer can claim the drag before the navigation stack's
    /// full-width back swipe and the page's scroll do: a sideways pull on the switch moves the
    /// knob, never the page behind it.
    @objc private func slid(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            drag = Drag(startProgress: progress)
            grip(true)
            stopAmbient()
        case .changed:
            guard let drag else { return }
            let shown = Self.resisted(drag.startProgress + pan.translation(in: self).x / travel)
            if (progress < 0.5) != (shown < 0.5) { HapticEngine.shared.play(.notch) }
            progress = shown
            place(shown)
        case .ended:
            guard drag != nil else { return }
            drag = nil
            grip(false)
            let velocity = pan.velocity(in: self).x
            commit(progress + velocity * 0.12 / travel > 0.5, velocity: velocity)
        case .cancelled, .failed:
            guard drag != nil else { return }
            drag = nil
            grip(false)
            settleBack()
            ambient()
        default:
            break
        }
    }

    /// A finger pulling past either end moves the knob a quarter as far, and never past a short
    /// stretch, so the stop is felt rather than hit.
    private static func resisted(_ raw: CGFloat) -> CGFloat {
        if raw < 0 { return max(-0.08, raw * 0.25) }
        if raw > 1 { return min(1.08, 1 + (raw - 1) * 0.25) }
        return raw
    }

    /// The knob swells a little under the finger that holds it.
    private func grip(_ held: Bool) {
        let target: CGAffineTransform = held && !stillness ? CGAffineTransform(scaleX: 1.1, y: 1.1) : .identity
        UIView.animate(
            withDuration: held ? 0.18 : 0.4, delay: 0, usingSpringWithDamping: held ? 1 : 0.55,
            initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.knob.transform = target
        }
    }

    /// Reads to VoiceOver exactly as the system's own switch does: the traits and the on and off
    /// value are borrowed from a `UISwitch`, so it is announced as a switch in every language
    /// without this control guessing at how the platform words one.
    private func refreshAccessibility() {
        isAccessibilityElement = true
        accessibilityLabel = MetalChatWords.name
        accessibilityHint = MetalChatWords.hint
        let twin = Self.accessibilityTwin
        twin.isOn = isOn
        twin.isEnabled = isEnabled
        accessibilityTraits = twin.accessibilityTraits
        accessibilityValue = twin.accessibilityValue
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        commit(!isOn, velocity: 0)
        return true
    }
}

extension MetalChatSwitch: UIGestureRecognizerDelegate {
    /// Claims only a drag that starts sideways, so a vertical swipe over the switch still scrolls.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === slide else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        guard isEnabled else { return false }
        let velocity = slide.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }

    /// Every other recognizer under the finger, the back swipe and the scroll among them, waits
    /// for the switch's own drag to fail before it may begin.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === slide
    }
}
