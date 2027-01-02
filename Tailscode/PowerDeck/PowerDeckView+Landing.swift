import MidgarCore
import TailscodeCore
import UIKit

/// How the agent gets to a key and what its landing does to the row.
extension PowerDeckView {
    /// How long the agent takes to come down from over a key, and to leap from one key to another.
    private static let drop = 0.085, leap = 0.24
    /// How high a leap goes over the row.
    private static let height: CGFloat = 26

    /// Takes the agent to the key at `index` and lands it there as `press` says: at once from over it, or
    /// held up while its power gathers, and on the blow the key gives, its neighbours are pushed aside
    /// and the light breaks out from it. Where that blow is on its way already, for a level taken under a
    /// finger that has just let go, the agent only comes down with it.
    func strike(_ index: Int, press: PowerPress, from leap: Leap, isStruck: Bool = false) {
        guard let layout, window != nil else { return settle() }
        if !isStruck { callOff() }
        journeys += 1
        let mine = journeys, isStill = UIAccessibility.isReduceMotionEnabled
        stands = index
        let travel = leap == .balloon ? Self.drop : Self.leap
        let lands = isStill ? 0 : max(press.lands, travel), falls = max(0, lands - travel)
        wear(index)
        perch.isHidden = false
        for (at, cap) in caps.enumerated() {
            let isLit = at == index
            cap.stand(lit: isLit, by: { DeckMotion.ease(isLit ? 0.1 : 0.2) }, after: isLit ? lands : 0)
        }
        shine(from: index, over: press.way == .up ? 0.2 : 0.4)
        if leap == .balloon {
            if balloon.isOpen, falls > 0.01 { inflate(over: index) }
            balloon.close(into: layout.keys[index].box, corner: CGFloat(layout.build.keyCorner), over: travel, after: falls)
        }
        if isStill {
            fade(to: index)
        } else {
            fly(to: index, press: press, falls: falls, lands: lands, leaps: leap == .row)
            if !isStruck { blow(index, press: press, after: lands) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (lands + 0.4) / TransformationStage.pace) { [weak self] in
            guard let self, self.journeys == mine else { return }
            if !self.balloon.isOpen { self.balloon.vanish() }
            self.sharpen(isUp: false)
        }
    }

    /// Takes the level of the key a finger rests on, where the finger holds the agent up: the agent gathers there
    /// for as long as `press` has it, and the blow goes through it and out from the key under it.
    func burn(_ index: Int, press: PowerPress) {
        stands = index
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let wait = press.lands, force = press.breaks ? 1 : 0.35
        if let quake = press.quake, wait > 0 { shudder(quake, over: wait) }
        perch.layer.shake(
            "transform.scale", [0, 0.24 * force, -0.1 * force, 0.05 * force, 0], at: [0, 0.2, 0.5, 0.76, 1], over: 0.46, after: wait,
            named: "surge")
        balloon.take(force, after: wait)
        blow(index, press: press, after: wait)
    }

    /// The blow of a level taken, going out from the key at `index` `delay` seconds from now.
    private func blow(_ index: Int, press: PowerPress, after delay: Double) {
        lands = CACurrentMediaTime() + delay / TransformationStage.pace
        hit(index, force: press.breaks ? 1 : 0.4, after: delay)
        for light in lights where press.breaks {
            light.swell(lands: delay)
            light.wave(after: delay)
        }
        if let jolt = press.jolt { rock(jolt, after: delay) }
    }

    /// Calls off a blow that has yet to land, for a finger that is already past its key.
    func callOff() {
        guard lands > CACurrentMediaTime() else { return }
        lands = 0
        caps.forEach { $0.callOff() }
        balloon.callOff()
        for part in [keys, perch, balloon] { part.layer.removeAnimation(forKey: "rock") }
        for name in ["quake", "surge"] { perch.layer.removeAnimation(forKey: name) }
        lights.forEach { $0.still() }
    }

    private func shudder(_ quake: PowerMoment.Quake, over duration: Double) {
        let samples = 48
        perch.layer.shake(
            "transform.translation.x", (0...samples).map { quake.offset(at: quake.duration * Double($0) / Double(samples)) },
            over: duration, after: 0, named: "quake")
    }

    /// The agent's way from wherever it is on screen to the key: up and over where it `leaps`, a shudder
    /// while its power gathers, down onto the key fastest at the end, and the give and spring of
    /// something that landed on its feet. It sets out by the clock the key's give and the blow are timed
    /// by, not with the frame, so a phone slow to draw the pick still has the feet touch down on the flash.
    private func fly(to index: Int, press: PowerPress, falls: Double, lands: Double, leaps: Bool) {
        let from = (perch.layer.presentation() ?? perch.layer).position
        let now = (perch.layer.presentation() ?? perch.layer).transform
        let home = home(index), over = lands + 0.36, small = Self.small
        let up = CATransform3DMakeScale(leaps ? small * 1.3 : 1, leaps ? small * 1.3 : 1, 1)
        let squash = press.breaks ? 1.0 : 0.45
        func stood(_ x: CGFloat, _ y: CGFloat) -> CATransform3D {
            CATransform3DMakeScale(small * (1 + x * CGFloat(squash)), small * (1 + y * CGFloat(squash)), 1)
        }
        var places = [from], shapes = [now], times = [0.0], timing = [CAMediaTimingFunction]()
        if leaps {
            let apex = CGPoint(x: (from.x + home.x) / 2, y: min(from.y, home.y) - Self.height)
            let rise = min(falls + Self.leap * 0.5, lands * 0.62)
            if press.lands > Self.leap * 1.2 {
                places += [CGPoint(x: home.x, y: apex.y), CGPoint(x: home.x, y: apex.y - 3)]
                shapes += [up, up]
                times += [min(0.2, falls), falls + Self.leap * 0.55]
                timing += [DeckMotion.leaving, DeckMotion.gliding]
            } else {
                places.append(apex)
                shapes.append(up)
                times.append(rise)
                timing.append(CAMediaTimingFunction(controlPoints: 0.2, 0.7, 0.5, 1))
            }
        } else if falls > 0.01 {
            let aloft = aloft(index)
            places += [aloft, CGPoint(x: aloft.x, y: aloft.y - 5)]
            shapes += [up, CATransform3DMakeScale(1.07, 1.07, 1)]
            times += [DeckMotion.arrives(within: falls), falls]
            timing += [DeckMotion.leaving, DeckMotion.gliding]
        }
        places += [home, home, home, home, home]
        shapes += [stood(0.3, -0.3), stood(-0.12, 0.17), stood(0.06, -0.07), stood(-0.02, 0.02), stood(0, 0)]
        times += [lands, lands + 0.1, lands + 0.19, lands + 0.27, over]
        timing += [DeckMotion.falling] + Array(repeating: DeckMotion.gliding, count: 4)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        perch.layer.position = home
        perch.layer.transform = CATransform3DMakeScale(small, small, 1)
        for key in ["position", "transform"] { perch.layer.removeAnimation(forKey: key) }
        CATransaction.commit()
        let travel = CAKeyframeAnimation(keyPath: "position"), form = CAKeyframeAnimation(keyPath: "transform")
        travel.values = places.map { NSValue(cgPoint: $0) }
        form.values = shapes.map { NSValue(caTransform3D: $0) }
        for move in [travel, form] {
            move.keyTimes = times.map { NSNumber(value: $0 / over) }
            move.timingFunctions = timing
        }
        let whole = CAAnimationGroup()
        whole.animations = [travel, form]
        whole.duration = over
        whole.preferredFrameRateRange = DeckMotion.quick
        whole.beginTime = perch.layer.convertTime(CACurrentMediaTime(), from: nil)
        perch.layer.add(whole, forKey: "land")
        perch.layer.removeAnimation(forKey: "surge")
        if let quake = press.quake, falls > 0 { shudder(quake, over: falls) }
    }

    /// The blow on the row, as hard as `force`, `delay` seconds from now.
    func hit(_ index: Int, force: Double, after delay: Double) {
        caps[index].take(force, after: delay)
        guard force > 0.5, let layout else { return }
        let middle = layout.keys[index].midX
        for (at, cap) in caps.enumerated() where at != index {
            let away = abs(at - index), side: Double = layout.keys[at].midX > middle ? 1 : -1
            cap.shove(side * 3.4 * force / Double(away), after: delay + 0.016 * Double(away))
        }
    }

    /// The keys knocked down into the keyboard with the window, and back up.
    private func rock(_ jolt: PowerMoment.Jolt, after delay: Double) {
        let samples = 40
        let path = (0...samples).map { jolt.offset(since: jolt.duration * Double($0) / Double(samples)) * 0.5 }
        for part in [keys, perch, balloon] { part.layer.shake("transform.translation.y", path, over: jolt.duration, after: delay, named: "rock") }
    }

    /// The agent gone from where it was and there on its key, for a person who asked for less motion.
    private func fade(to index: Int) {
        put(perch, at: home(index), Self.small)
        perch.layer.removeAnimation(forKey: "land")
        perch.layer.bring("opacity", to: Float(1), by: nil)
        let appear = CABasicAnimation(keyPath: "opacity")
        appear.preferredFrameRateRange = MidgarFrameRate.motion.range()
        appear.fromValue = 0
        appear.toValue = 1
        appear.duration = 0.2
        perch.layer.add(appear, forKey: "appear")
    }

    /// The ground the keys stand on and the light on it. On glass it is a panel fused to the keyboard:
    /// rounded where the keyboard would have been, and running down round the corners the keyboard still has,
    /// as its edge does to where they cover it.
    /// A flat keyboard's is drawn by the system. Where the keyboard under the row is drawn here, its ground is
    /// this one's too, and with no levels to stand on it the keyboard is alone.
    func layGround() {
        let wide = bounds.width, high = CGFloat(finish.build.height), round = CGFloat(finish.build.corner)
        let row = CGRect(x: 0, y: 0, width: wide, height: high), under = CGRect(x: 0, y: high, width: wide, height: below).spread(by: spill)
        let isRow = content != nil, isDrawn = board != nil
        let whole = !isDrawn ? row.spread(by: spill) : isRow ? row.union(under) : under
        let slab =
            isDrawn
            ? KeyboardFinish.outline(whole.extended(by: 6 * round), round: round)
            : Self.slab(width: wide, height: high, round: round, spill: spill)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ground.frame = whole
        ground.backgroundColor = isDrawn && !finish.isGlass ? finish.panel(dark: dark) : nil
        let panels = [blur, panel] as [UIView]
        for part in panels { part.isHidden = !finish.isGlass || !(isRow || isDrawn) }
        rim.isHidden = !finish.isGlass || !isRow
        if finish.isGlass {
            let field = CGRect(x: 0, y: 0, width: wide, height: whole.maxY + 6 * round).spread(by: spill)
            for part in panels {
                part.frame = field
                part.bounds = field
            }
            blur.mask?.frame = field
            blur.mask?.bounds = field
            for shape in [blur.mask as? DeckShape, panel] { shape?.cut.path = slab }
            panel.cut.fillColor = finish.panel(dark: dark).cgColor
            rim.frame = row.extended(by: 2 * round)
            let edge = finish.edge(dark: dark, long: high + 1.2 * round)
            rim.lay(round: round, edge: spill == .zero ? edge : edge.landing(at: Double(high)), foot: high, spill: spill)
        }
        layLight(on: row, under: under, slab: slab, round: round)
        board?.frame = under
        board?.isHidden = under.isEmpty
        board?.lay(finish, dark: dark)
        CATransaction.commit()
    }

    /// Lays the light on the `row`, cut to its `slab`, and on past its foot: behind the keyboard `under` it,
    /// whose lower corners are the screen's own, or over one that is drawn here, in the colours that keyboard's
    /// glass gives it. Where the keyboard lets none through, the light goes out at the foot.
    private func layLight(on row: CGRect, under: CGRect, slab: CGPath, round: CGFloat) {
        let finish = finish, dark = dark, isDrawn = board != nil
        let onRow: PowerDeckLight.Field =
            if !finish.isClear {
                .init(area: row, upper: round, fades: true)
            } else if isDrawn {
                .init(area: row.union(under), upper: round, lower: lower)
            } else {
                .init(area: row.extended(by: 2 * round).spread(by: spill), outline: slab, dies: spill)
            }
        light.lay(onRow, gain: finish.gain) { finish.seen($0, dark: dark) }
        behind.lay(finish.isClear && !isDrawn ? .init(area: under, dies: spill) : nil, gain: finish.gain) { $0 }
        bed.frame = under
        bed.bounds.origin = under.origin
        guard #available(iOS 26, *) else { return }
        let isOpen = (left: spill.left > 0, right: spill.right > 0)
        bed.cornerConfiguration = .corners(
            topLeftRadius: .fixed(isOpen.left ? 0 : round), topRightRadius: .fixed(isOpen.right ? 0 : round),
            bottomLeftRadius: isOpen.left ? .fixed(0) : .containerConcentric(),
            bottomRightRadius: isOpen.right ? .fixed(0) : .containerConcentric())
    }

    /// The panel's outline: the keyboard's own upper corners at its top, and a foot cut out to the ones the
    /// keyboard still has under it, a hair lower so nothing shows between the two. Where the keyboard runs on past
    /// an end of the row its edge is straight there, and the foot flows out onto it.
    private static func slab(width: CGFloat, height: CGFloat, round: CGFloat, spill: UIEdgeInsets) -> CGPath {
        let hair: CGFloat = 1, long = height + 6 * round
        let away = UIEdgeInsets(top: 0, left: spill.left > 0 ? 4 * round : 0, bottom: 0, right: spill.right > 0 ? 4 * round : 0)
        let board = KeyboardFinish.outline(CGRect(x: 0, y: height + hair, width: width, height: long).spread(by: away), round: round)
        let past = CGPath(rect: CGRect(x: 0, y: height + 2 * round, width: width, height: long).spread(by: away), transform: nil)
        return KeyboardFinish.outline(CGRect(x: 0, y: 0, width: width, height: long), round: round, foot: height, spill: spill)
            .subtracting(board).subtracting(past)
    }
}

extension CGRect {
    /// The same box reaching `points` further down.
    fileprivate func extended(by points: CGFloat) -> CGRect { CGRect(x: minX, y: minY, width: width, height: height + points) }

    /// The same box reaching further out to either side.
    func spread(by spill: UIEdgeInsets) -> CGRect { CGRect(x: minX - spill.left, y: minY, width: width + spill.left + spill.right, height: height) }
}
