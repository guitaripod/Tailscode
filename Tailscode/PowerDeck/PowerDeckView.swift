import TailscodeCore
import UIKit

/// The levels as a row of the keyboard: a key for each, cold to hot, and the agent the next message
/// goes to standing on the one it goes out at, in that level's form, with the form's light burning under
/// the whole keyboard from there.
///
/// A key pressed pops up as a letter's does and holds the agent up in the form it would take; a finger
/// that slides on takes it along the row. Let go, the agent comes down on its key with the blow the
/// message box, the window and the hand take (`PowerPress`), and its light breaks out under the keys.
/// The row says only which level was picked. Whoever shows it a chat changes the level and then tells
/// it to answer (`answer`), so a level picked anywhere else moves the agent the same way.
@MainActor
final class PowerDeckView: UIControl, PowerKeys {
    /// What the row shows: the levels and the one in force, and who stands on it.
    struct Content: Equatable {
        var deck: PowerDeck
        var crest: AgentCrest?
        var seed: String
    }

    /// Where the agent comes down from.
    enum Leap {
        /// Held up over the key it was let go on.
        case balloon
        /// Standing on whatever key it is on, which may be this one.
        case row
    }

    let ground = UIView()
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    let panel = DeckShape()
    /// The light on the row, and the one behind the keyboard the system draws under it.
    let light = PowerDeckLight(), behind = PowerDeckLight()
    /// Where the light behind the keyboard lies, cut to the keyboard's own outline.
    let bed = UIView()
    let rim = DeckRim()
    /// The keyboard under the row, where it is drawn here and not by the system.
    let board: DeckBoard?
    let keys = UIView()
    let balloon = PowerDeckBalloon()
    /// Carries the agent, held by its feet: at its full size in the balloon and half of it on a key.
    let perch = UIView()
    let agent = AgentFaceView(size: .key(PowerDeckView.lifted))
    var caps: [PowerDeckCap] = []
    private(set) var layout: PowerDeckLayout?
    private(set) var content: Content?
    private(set) var finish = KeyboardFinish.of(UITraitCollection(userInterfaceIdiom: .phone))
    /// The key the agent stands on, or is on its way to.
    var stands: Int?
    /// The key under a finger.
    private(set) var held: Int?
    /// Where the agent sets out from for a level just asked for here, until that level is in force.
    private var asked: Leap?
    /// Whether a level changed that nobody has answered yet.
    private var isOwed = false
    /// Counts the times the agent set out, so whatever an earlier one left to do is dropped.
    var journeys = 0
    /// How far the keyboard reaches under the row, and how round the lower corners are of one drawn here.
    private(set) var below: CGFloat = 0
    private(set) var lower: CGFloat = 0
    private var laid = CGSize.zero
    private var watch: PowerWatch?

    /// Asks for the level of a key let go of.
    var onPick: ((String) -> Void)?

    /// The agent's square held up over a key, and how much of that it is on one.
    static let lifted: CGFloat = 68, small: CGFloat = 0.48
    /// How far down its square the agent's feet are, and how far down a key it stands.
    static let feet: CGFloat = 0.735, standsAt: CGFloat = 21.5

    /// A row for the keyboard the system draws, or on one drawn under it for a page that shows one.
    init(isDrawn: Bool = false) {
        board = isDrawn ? DeckBoard() : nil
        super.init(frame: .zero)
        build()
        watch = PowerWatch { [weak self] in self?.dress() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        clipsToBounds = false
        layer.speed = Float(TransformationStage.pace)
        blur.mask = DeckShape()
        let glow = UIView()
        for view in [blur, ground, bed, glow, keys, perch] { view.isUserInteractionEnabled = false }
        for (light, place) in [(light, glow), (behind, bed)] { place.layer.addSublayer(light.layer) }
        bed.clipsToBounds = true
        perch.bounds = CGRect(x: 0, y: 0, width: Self.lifted, height: Self.lifted)
        perch.layer.anchorPoint = CGPoint(x: 0.5, y: Self.feet)
        perch.isHidden = true
        agent.translatesAutoresizingMaskIntoConstraints = true
        agent.frame = perch.bounds
        agent.pace = TransformationStage.pace
        perch.addSubview(agent)
        for view in [blur, ground, panel, bed, glow, rim, board, keys, balloon, perch] as [UIView?] { view.map(addSubview) }
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self, ThemeIdentityTrait.self, UITraitUserInterfaceIdiom.self,
        ]) { (deck: PowerDeckView, _) in deck.relay() }
        for change in [
            UIAccessibility.reduceTransparencyStatusDidChangeNotification, UIAccessibility.buttonShapesEnabledStatusDidChangeNotification,
        ] {
            NotificationCenter.default.addObserver(self, selector: #selector(relay), name: change, object: nil)
        }
        isAccessibilityElement = false
        accessibilityLabel = String(localized: "Effort")
        accessibilityContainerType = .semanticGroup
    }

    var dark: Bool { traitCollection.userInterfaceStyle == .dark }
    var lights: [PowerDeckLight] { [light, behind] }

    override var isEnabled: Bool {
        didSet { for view in [keys, perch] { view.alpha = isEnabled ? 1 : 0.5 } }
    }

    /// Fits the light to a keyboard that reaches `below` under the row, rounded by `lower` there where it is
    /// drawn here. Nothing else on the row hangs on that, and a row that is made keeps what is on it: this is
    /// told in the turn the keyboard sets out in, which leaves a frame late for whatever is made there.
    func stand(over below: CGFloat, lower: CGFloat = 0) {
        guard below != self.below || lower != self.lower else { return }
        self.below = below
        self.lower = lower
        guard laid == bounds.size, laid.width > 0 else { return relay() }
        UIView.performWithoutAnimation(layGround)
    }

    /// Lays everything again, in whatever light and on whatever keyboard it now stands.
    @objc private func relay() {
        laid = .zero
        setNeedsLayout()
    }

    /// Shows `content`, or nothing for a model with no levels. A level that moved is answered in the same
    /// turn by `answer` or, when nobody does, simply walked to. On a row nobody sees yet the agent just stands
    /// where it belongs.
    func show(_ content: Content?) {
        guard content != self.content else { return }
        let was = self.content
        self.content = content
        guard let content else { return empty() }
        guard was?.deck.keys == content.deck.keys, layout != nil, window != nil, alpha > 0 else {
            if was?.deck.keys != content.deck.keys { stock(content.deck) }
            return settle()
        }
        if held == nil, content.deck.lit != stands {
            isOwed = true
            DispatchQueue.main.async { [weak self] in self?.walk() }
        } else if held == nil {
            wear(stands)
        }
    }

    private func empty() {
        letGo()
        caps.forEach { $0.removeFromSuperview() }
        caps = []
        layout = nil
        relay()
        settle()
    }

    private func stock(_ deck: PowerDeck) {
        letGo()
        caps.forEach { $0.removeFromSuperview() }
        caps = deck.keys.enumerated().map { index, key in
            let cap = PowerDeckCap(key)
            cap.onActivate = { [weak self] in self?.press(index) }
            keys.addSubview(cap)
            return cap
        }
        accessibilityElements = caps
        relay()
    }

    /// The level in force changed because somebody picked it: the agent goes to its key and lands on it as
    /// the power has it, or without a blow while it is only being charged. Says where on the screen its key
    /// is when it was pressed here.
    func answer(gathering: Bool) -> CGPoint? {
        guard isOwed, let content, held == nil else { return nil }
        isOwed = false
        let leap = asked ?? .row, isPressed = asked != nil
        asked = nil
        guard let layout, let to = content.deck.lit else {
            settle()
            return nil
        }
        let from = stands.map { content.deck.keys[$0].tier } ?? .rest
        let press = Power.current.press(from: from, to: content.deck.keys[to].tier, moved: true)
        strike(to, press: gathering ? press.gathering : press, from: leap)
        guard isPressed, let screen = window?.windowScene?.screen else { return nil }
        return convert(source(layout, to), to: screen.coordinateSpace)
    }

    /// Strikes the key the agent stands on with a charge's whole blow, from the tier it began at.
    func land(from old: PowerTier) {
        guard held == nil, let stands, let deck = content?.deck, deck.keys[stands].tier > old else { return }
        strike(stands, press: Power.current.press(from: old, to: deck.keys[stands].tier, moved: true), from: .row)
    }

    /// Lights the whole keyboard from the agent's key with the blow of a message going out, `delay`
    /// seconds from now.
    func flare(after delay: Double) {
        guard held == nil, let stands, !UIAccessibility.isReduceMotionEnabled else { return }
        for light in lights {
            light.swell(lands: delay)
            light.wave(after: delay)
        }
        hit(stands, force: 0.7, after: delay)
    }

    /// Goes to the level in force without a blow, for one nobody answered.
    private func walk() {
        guard isOwed, held == nil, let deck = content?.deck else { return }
        isOwed = false
        let leap = asked ?? .row
        asked = nil
        guard let to = deck.lit else { return settle() }
        strike(to, press: .step(to: deck.keys[to].tier), from: leap)
    }

    /// Stands everything where the level in force has it, at once.
    func settle() {
        journeys += 1
        isOwed = false
        balloon.vanish()
        lights.forEach { $0.still() }
        perch.layer.removeAllAnimations()
        stands = content?.deck.lit
        for (index, cap) in caps.enumerated() {
            cap.layer.removeAllAnimations()
            cap.stand(lit: index == stands, by: nil)
        }
        wear(stands)
        perch.isHidden = stands == nil
        shine(from: stands, over: 0)
        guard layout != nil, let stands else { return }
        put(perch, at: home(stands), Self.small)
    }

    /// Burns the light of the level at `index` from its key, gliding there over `duration` seconds, or none.
    func shine(from index: Int?, over duration: Double) {
        guard let layout, let index else { return lights.forEach { $0.stand(nil, at: .zero, over: 0) } }
        let glow = glow(index), source = source(layout, index)
        for light in lights { light.stand(glow, at: source, over: duration) }
    }

    /// Reads the light every key burns with again, as power is set now.
    func dress() {
        guard let deck = content?.deck else { return }
        for (key, cap) in zip(deck.keys, caps) { cap.dress(Power.current.backlight(key.tier)) }
        agent.dress()
        guard held == nil, stands != nil else { return }
        shine(from: stands, over: 0.2)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laid, bounds.width > 0 else { return }
        laid = bounds.size
        UIView.performWithoutAnimation(lay)
    }

    /// Puts everything in its place at once. The keyboard lays a row out inside its own rise and fall, and
    /// what is on the row rides along with it: nothing may set out from where it was made.
    private func lay() {
        finish = KeyboardFinish.of(traitCollection, across: bounds.width)
        layGround()
        guard let content else { return }
        let layout = PowerDeckLayout(
            width: Double(bounds.width), count: content.deck.keys.count, build: finish.build,
            rightToLeft: effectiveUserInterfaceLayoutDirection == .rightToLeft)
        self.layout = layout
        layKeys(layout, content.deck)
        dress()
        letGo()
        settle()
        subviews.forEach { $0.layoutIfNeeded() }
    }

    private func layKeys(_ layout: PowerDeckLayout, _ deck: PowerDeck) {
        keys.frame = bounds
        balloon.frame = bounds
        guard let first = layout.keys.first else { return }
        let font = finish.word(for: deck.keys.map(\.word), on: CGFloat(first.width))
        for (index, cap) in caps.enumerated() {
            cap.frame = layout.keys[index].box
            cap.lay(corners: layout.corners(index), word: font, finish: finish)
        }
    }

    /// Where the agent's feet are on the key at `index`, its picture on whole pixels.
    func home(_ index: Int) -> CGPoint {
        guard let key = layout?.keys[index] else { return .zero }
        let scale = max(1, traitCollection.displayScale)
        return CGPoint(x: (CGFloat(key.midX) * scale).rounded() / scale, y: ((CGFloat(key.y) + Self.standsAt) * scale).rounded() / scale)
    }

    /// Where its feet are held up over the key at `index`.
    func aloft(_ index: Int) -> CGPoint {
        guard let body = layout?.balloon(index) else { return .zero }
        return CGPoint(
            x: CGFloat(body.midX), y: CGFloat(body.y) + PowerDeckBalloon.agentAt + (Self.feet - 0.5) * Self.lifted)
    }

    func put(_ perch: UIView, at feet: CGPoint, _ scale: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        perch.layer.position = feet
        perch.layer.transform = CATransform3DMakeScale(scale, scale, 1)
        CATransaction.commit()
        sharpen(isUp: scale > Self.small)
    }

    /// Paints the agent with as many dots as it is seen at, so one standing on a key is as sharp as one
    /// drawn that small and costs no more.
    func sharpen(isUp: Bool) {
        let whole = max(1, traitCollection.displayScale), wanted = isUp ? whole : whole * Self.small
        guard agent.traitCollection.displayScale != wanted else { return }
        agent.traitOverrides.displayScale = wanted
        agent.dress()
    }

    /// Has the agent wear the form of the level at `index`.
    func wear(_ index: Int?) {
        guard let content else { return }
        let tier = index.map { content.deck.keys[$0].tier } ?? .rest
        agent.show(content.crest?.wearing(tier), icon: nil, seed: content.seed)
    }

    func glow(_ index: Int) -> PowerBacklight? { content.flatMap { Power.current.backlight($0.deck.keys[index].tier) } }

    func source(_ layout: PowerDeckLayout, _ index: Int) -> CGPoint {
        CGPoint(x: layout.keys[index].midX, y: layout.build.height * 0.52)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard isEnabled, let index = layout?.key(at: Double(touch.location(in: self).x), held: nil) else { return false }
        UIDevice.current.playInputClick()
        hold(index)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard let layout else { return false }
        let at = touch.location(in: self)
        if layout.isLeft(at: Double(at.y)) {
            if held != nil { drop() }
        } else if let index = layout.key(at: Double(at.x), held: held), index != held {
            hold(index)
        }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) { release() }

    override func cancelTracking(with event: UIEvent?) { if held != nil { drop() } }

    /// A key picked without a finger on it, by a screen reader: nothing is held up, and the agent goes there
    /// from the key it is on.
    private func press(_ index: Int) {
        guard isEnabled, held == nil, let deck = content?.deck, index != deck.lit else { return }
        ask(for: index, from: .row)
    }

    /// Lifts the agent over the key at `index` in the form it would take there.
    func hold(_ index: Int) {
        guard let layout, let content else { return }
        if EffortRail.ticks(from: held ?? stands, to: index) { Theme.Haptics.notch() }
        let isFirst = held == nil
        held = index
        journeys += 1
        let key = content.deck.keys[index]
        if isFirst {
            for cap in caps { cap.stand(lit: false, by: { DeckMotion.ease(0.12) }) }
            perch.isHidden = false
            sharpen(isUp: true)
        }
        balloon.open(
            over: layout.keys[index].box, body: layout.balloon(index).box, says: key, light: glow(index),
            round: CGFloat(layout.build.keyCorner))
        wear(index)
        let place = perch.layer.seen("position"), size = perch.layer.seen("transform")
        for name in ["land", "quake", "rock"] { perch.layer.removeAnimation(forKey: name) }
        perch.layer.bring("position", to: NSValue(cgPoint: aloft(index)), from: place, by: DeckMotion.pop)
        perch.layer.bring("transform", to: NSValue(caTransform3D: CATransform3DIdentity), from: size, by: DeckMotion.pop)
        lights.forEach { $0.still() }
        shine(from: index, over: 0.2)
    }

    /// Asks for the level under the finger, or puts the agent back where it stood on the same one.
    func release() {
        guard let index = held, let deck = content?.deck else { return }
        guard index != deck.lit else { return drop() }
        held = nil
        ask(for: index, from: .balloon)
    }

    /// Asks for the level at `index`, and puts the agent back where it stood when nobody gave it.
    private func ask(for index: Int, from leap: Leap) {
        guard let level = content?.deck.keys[index].level else { return }
        asked = leap
        onPick?(level)
        guard asked != nil else { return }
        isOwed = true
        walk()
    }

    /// Chooses nothing: the agent goes back to the key it stood on.
    private func drop() {
        held = nil
        guard let deck = content?.deck, let to = deck.lit else { return settle() }
        strike(to, press: .step(to: deck.keys[to].tier), from: .balloon)
    }

    private func letGo() {
        guard held != nil || isTracking else { return }
        held = nil
        cancelTracking(with: nil)
    }
}

extension PowerDeckLayout.Rect {
    var box: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
