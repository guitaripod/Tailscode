import ObjectiveC
import UIKit

/// The top edge of the keyboard as it is drawn, for content that stands on it. It is the system's own
/// guide where that one is right, and set straight where it is not:
/// - On an iPhone in landscape it leaves out the suggestion bar and reports the keyboard about 55 points
///   lower than it sits. There this guide takes whichever is higher, that one or the frame the keyboard
///   announces.
/// - It forgets the row the app put on the keyboard (`KeyboardPlace.row`) while a finger pulls the keyboard
///   down, and what stands on it would sink behind the row.
/// - It goes on counting that row when the keyboard leaves, and lets go of it only once the keyboard is gone,
///   so what came down with it would stop short and drop the rest of the way.
/// - It stops at the safe area, which the row is still above when the keys under it are not.
/// - While a device turns, it and the announced frames are both wrong several times over, the first time before
///   the app is told of the turn (`KeyboardPlace.strays`), and right only once the turn is done. Until then this
///   guide stands as high as the keyboard last did on the side it turns to (`KeyboardPlace.height`), so what
///   stands on the keyboard turns with it.
/// - While a hand sizes a window of the iPad, both have the keyboard grow and shrink with the window, and the keys
///   stay where they are (`KeyboardPlace.isBeingSized`), and so does this guide.
///
/// The system's guide is not required to be right: a constraint near to required that holds content to the foot
/// of the screen wins over it, and it then says there is no keyboard. Such a one stays well below (`StudioRoom.resting`).
@MainActor
final class KeyboardTopGuide: UILayoutGuide {
    /// Tells every guide where the top of the keyboard on the glass is going, where the system does not.
    private static let moves = Notification.Name("KeyboardTopGuide.moves")
    /// Tells every guide to stay where it is until the keyboard says where it is going.
    private static let holds = Notification.Name("KeyboardTopGuide.holds")
    /// Tells every guide that a keyboard which is not up has been handed a row.
    private static let readies = Notification.Name("KeyboardTopGuide.readies")
    /// How long after a turn the keyboard goes on correcting where it says it stands.
    private static let settling = 0.6

    private var announcedTop: NSLayoutConstraint!
    private var systemTop: NSLayoutConstraint!
    private var safeTop: NSLayoutConstraint!
    /// Whether it stops at the safe area once there is no keyboard. Glass that goes on under the home indicator
    /// goes all the way down with it.
    var stopsAtSafeArea = true {
        didSet { safeTop.isActive = stopsAtSafeArea }
    }
    /// Whether the keyboard last said it was leaving, or has: once a finger has pulled the keys off the glass the
    /// row alone is left for a moment, and iOS 26 then moves its own guide off twice over.
    private var isAway = false
    /// How much of the keyboard lies below the host, for one that covers the host's foot.
    private var beneath: CGFloat?
    /// Whether the guide is held where it is, how often it has been, and the last frame announced.
    private var isHeld = false, holds = 0, announced: CGRect?
    /// Whether the device is turning with the keyboard up, and whether the keyboard was handed a row before it had
    /// said that it is coming.
    private var isTurning = false, isRising = false
    /// The curve the keyboard last came or went on.
    private var curve: UInt = 7

    /// How much of the host the announced keyboard covers, known before the layout that makes room for it.
    var overlap: CGFloat { -announcedTop.constant }

    fileprivate func install(in host: UIView) {
        host.addLayoutGuide(self)
        host.keyboardLayoutGuide.usesBottomSafeArea = false
        announcedTop = topAnchor.constraint(lessThanOrEqualTo: host.bottomAnchor)
        systemTop = topAnchor.constraint(lessThanOrEqualTo: host.keyboardLayoutGuide.topAnchor)
        safeTop = topAnchor.constraint(lessThanOrEqualTo: host.safeAreaLayoutGuide.bottomAnchor)
        let mark = SystemTopMark { [weak self] in self?.straighten() }
        host.insertSubview(mark, at: 0)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: host.leadingAnchor),
            trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bottomAnchor.constraint(equalTo: host.bottomAnchor),
            systemTop, safeTop,
            topAnchor.constraint(equalTo: host.bottomAnchor).withPriority(.defaultLow),
            mark.topAnchor.constraint(equalTo: host.keyboardLayoutGuide.topAnchor),
            mark.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            mark.widthAnchor.constraint(equalToConstant: 0),
            mark.heightAnchor.constraint(equalToConstant: 0),
        ])
        heed(in: host)
        host.registerForTraitChanges([UITraitVerticalSizeClass.self]) { [weak self] (host: UIView, _) in self?.turn(host) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardMoves), name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(topMoves), name: Self.moves, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(topStays), name: Self.holds, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(topStays), name: KeyboardPlace.strays, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(topRests), name: Self.readies, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(topTurns), name: KeyboardPlace.turns, object: nil)
    }

    /// Heeds the system's guide unless held or on the way out, and the announced frame only where that one leaves
    /// something out.
    private func heed(in host: UIView) {
        systemTop.isActive = !isHeld && !isAway
        announcedTop.isActive = isHeld || host.traitCollection.verticalSizeClass == .compact
    }

    /// Holds the guide for a turn of the phone with the keyboard up, inside the turn's own animation.
    private func turn(_ host: UIView) {
        guard let window = host.window, let turn = window.rootViewController?.transitionCoordinator,
            hold(on: window.screen.bounds.size, with: 0, through: turn, in: host)
        else { return heed(in: host) }
    }

    /// Holds it for the turn of a device that has room for the row either way up, which stays on the keyboard.
    @objc private func topTurns(_ note: Notification) {
        guard let turn = note.object as? KeyboardPlace.Turn, let host = owningView, host.window != nil else { return }
        _ = hold(on: turn.screen, with: KeyboardPlace.reach, through: turn.coordinator, in: host)
    }

    /// Holds the guide as high as the keyboard last stood on such a `screen` with `row` on it, while a keyboard of
    /// keys is up and until the `turn` is over, and says whether it does.
    private func hold(on screen: CGSize, with row: CGFloat, through turn: any UIViewControllerTransitionCoordinator, in host: UIView) -> Bool {
        guard let beneath, KeyboardPlace.isWhole(overlap + beneath), let height = KeyboardPlace.height(on: screen) else { return false }
        let hold = hold(at: height + row - beneath, in: host)
        isTurning = true
        turn.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self, self.holds == hold else { return }
            self.isTurning = false
            self.letGo(hold)
        }
        return true
    }

    /// Holds the guide `overlap` up the host whatever the system's says, and gives the hold to let go of.
    private func hold(at overlap: CGFloat, in host: UIView) -> Int {
        holds += 1
        isHeld = true
        announcedTop.constant = -overlap
        heed(in: host)
        return holds
    }

    /// Lets go of a hold nothing has ended before, once the keyboard has had this long to settle and no hand is on
    /// the edge of the window.
    private func letGo(_ hold: Int, after wait: Double = settling) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.isHeld, self.holds == hold else { return }
            guard !KeyboardPlace.isBeingSized(self.owningView?.window) else { return self.letGo(hold, after: wait) }
            self.settle(over: 0.2)
        }
    }

    /// Ends a hold, and goes to where the keyboard last said it stands.
    private func settle(over duration: Double) {
        guard let host = owningView else { return }
        isHeld = false
        isTurning = false
        isRising = false
        heed(in: host)
        follow(announced, duration: duration)
    }

    /// Keeps everything that stands on the keyboard where it is for a row it is about to be handed: the system
    /// lays out what follows its guide at once, and only then tells the keyboard's own motion. One that is only
    /// setting out has its guide sent up twice by iOS 26, so what it announces is all that counts until it is up.
    static func hold() { NotificationCenter.default.post(name: holds, object: nil) }

    @objc private func topStays() {
        guard let host = owningView, host.window != nil else { return }
        isRising = beneath == nil
        letGo(hold(at: overlap, in: host), after: isRising ? 0.7 : Self.settling)
    }

    /// Has everything that stands on the keyboard wait for it to say it is coming up, with a row on it. The first
    /// time one does, the system animates its guide for the keys alone and then counts the row with no animation.
    static func ready() { NotificationCenter.default.post(name: readies, object: nil) }

    @objc private func topRests() {
        guard let host = owningView, overlap == 0, covers(host) <= 0 else { return }
        isAway = true
        heed(in: host)
    }

    /// Brings everything that stands on the keyboard to `top` on the screen, in the animation it is called in, and
    /// keeps it there until the keyboard says it has a place again: iOS 26 moves its own guide twice as far for a
    /// row that folds.
    static func move(to top: CGFloat) { NotificationCenter.default.post(name: moves, object: top) }

    @objc private func topMoves(_ note: Notification) {
        guard let top = note.object as? CGFloat, let host = owningView, let screen = host.window?.screen.bounds else { return }
        holds += 1
        isHeld = true
        announced = CGRect(x: 0, y: top, width: screen.width, height: screen.height - top)
        follow(announced, duration: UIView.inheritedAnimationDuration)
        host.setNeedsLayout()
        host.layoutIfNeeded()
        letGo(holds, after: 1)
    }

    /// Heeds a frame that takes the keyboard time to get to at any moment, which ends a hold, and one it has at
    /// once only while nothing holds the guide. In a turn only a keyboard that leaves is heeded. One flicked away
    /// on iOS 26 says it takes no time, inside an animation that does.
    @objc private func keyboardMoves(_ note: Notification) {
        let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect).map {
            KeyboardPlace.whole($0, in: owningView?.window)
        }
        if let end, let screen = owningView?.window?.screen.bounds.size, KeyboardPlace.isStray(end.height, on: screen) { return }
        if let end, slides(off: end) || stays(through: end) { return }
        announced = end
        let told = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        if told > 0, let way = note.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt { curve = way }
        let duration = max(told, UIView.inheritedAnimationDuration)
        if isTurning, !isGone { return }
        if isHeld, !isRising, duration > 0 { return settle(over: duration) }
        if !isHeld || isRising { follow(announced, duration: duration) }
    }

    /// Holds everything that stands on a keyboard which leaves for `end` with its page, as another takes the page's
    /// place in a navigation stack, and says whether it does: the keys go off sideways with the page then, whatever
    /// the keyboard announces, and only a way back that is broken off leaves them there.
    private func slides(off end: CGRect) -> Bool {
        guard let host = owningView, let screen = host.window?.screen.bounds, beneath != nil,
            KeyboardPlace.isLeaving(end, on: screen),
            let slide = (host.next as? UIViewController)?.transitionCoordinator, slide.presentationStyle == .none,
            let page = slide.view(forKey: .from), host.isDescendant(of: page)
        else { return false }
        let hold = hold(at: overlap, in: host), picture = picture(on: host)
        slide.animate(alongsideTransition: nil) { [weak self] slide in
            picture?.removeFromSuperview()
            guard let self, self.holds == hold else { return }
            slide.isCancelled ? self.settle(over: 0) : self.rest(host)
        }
        return true
    }

    /// Keeps everything that stands on a keyboard where it is for as long as a hand sizes the window, whatever `end`
    /// the keyboard announces short of leaving, and says whether it does.
    private func stays(through end: CGRect) -> Bool {
        guard let host = owningView, let window = host.window, beneath != nil, !isTurning, KeyboardPlace.isBeingSized(window),
            !KeyboardPlace.isLeaving(end, on: window.screen.bounds)
        else { return false }
        letGo(hold(at: overlap, in: host))
        follow(announced, duration: 0)
        return true
    }

    /// Puts a picture of the row on a `host` that takes its keyboard off sideways. iOS 26 takes the keys along and
    /// drops the row before the first frame, which would leave a gap over them all the way out.
    private func picture(on host: UIView) -> UIView? {
        if #available(iOS 27, *) { return nil }
        guard let row = KeyboardPlace.row, row.reach > 0, let picture = row.snapshotView(afterScreenUpdates: false) else { return nil }
        UIView.performWithoutAnimation {
            picture.frame = CGRect(x: 0, y: host.bounds.maxY - overlap, width: host.bounds.width, height: row.reach)
            picture.isUserInteractionEnabled = false
            host.addSubview(picture)
        }
        return picture
    }

    /// Stands at the foot of a host that comes back on screen from under one whose keyboard was put away with it.
    /// The system goes on counting that keyboard row for a moment, and would hold the content off the foot.
    func standAtFoot() {
        guard let host = owningView else { return }
        rest(host)
    }

    /// Stands at the foot of a `host` whose keyboard is gone, until the next one says it is coming.
    private func rest(_ host: UIView) {
        isHeld = false
        isAway = true
        beneath = nil
        announced = nil
        announcedTop.constant = 0
        heed(in: host)
    }

    /// Whether the last frame announced is off the screen, whichever way up the screen is in it: some of those
    /// announced in a turn still tell of the side it turns from.
    private var isGone: Bool {
        guard let announced, let screen = owningView?.window?.screen.bounds else { return true }
        let foot = abs(announced.width - screen.width) < 1 ? screen.height : screen.width
        return announced.minY >= foot - 1
    }

    /// Lifts the guide to the announced keyboard frame, in the host's coordinates, when the keyboard
    /// covers the host's bottom edge; a floating, hidden or elsewhere keyboard lets the system guide rule.
    private func follow(_ screenFrame: CGRect?, duration: Double) {
        guard let host = owningView, let window = host.window else { return }
        var overlap: CGFloat = 0
        if let screenFrame, !screenFrame.isEmpty {
            isAway = KeyboardPlace.isLeaving(screenFrame, on: window.screen.bounds)
            let inWindow = window.convert(screenFrame, from: window.screen.coordinateSpace)
            let frame = host.convert(inWindow, from: window)
            if !isAway, frame.maxY >= host.bounds.maxY - 1, frame.minX <= host.bounds.minX + 1,
                frame.maxX >= host.bounds.maxX - 1
            {
                overlap = max(0, host.bounds.maxY - frame.minY)
            }
        }
        if duration > 0 || isAway {
            let height = overlap > 0 ? screenFrame?.height : nil
            beneath = height.map { $0 - overlap }
            if let height { KeyboardPlace.note(height: height - KeyboardPlace.reach, on: window.screen.bounds.size) }
        }
        heed(in: host)
        guard announcedTop.constant != -overlap else { return straighten() }
        announcedTop.constant = -overlap
        straighten()
        host.setNeedsLayout()
        guard duration > 0 else { return }
        UIView.animate(
            withDuration: duration, delay: 0, options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState]
        ) { host.layoutIfNeeded() }
    }

    /// Sets the system's guide straight for the row on a keyboard a finger holds, wherever it has just moved to.
    /// A finger moves it with no animation, and the system counts the row again in the one that follows it. One
    /// that has gone astray is seen here first, in the layout that would take everything along.
    private func straighten() {
        guard let host = owningView, !isHeld, !isAway else { return }
        let keys = covers(host)
        if let beneath, let screen = host.window?.screen.bounds.size, KeyboardPlace.isStray(keys + beneath, on: screen) {
            return NotificationCenter.default.post(name: KeyboardPlace.strays, object: nil)
        }
        let isPulled = keys < overlap - 0.5 && !announcedTop.isActive && UIView.inheritedAnimationDuration == 0
        let lift = isPulled ? KeyboardPlace.reach : 0
        guard systemTop.constant != -lift else { return }
        systemTop.constant = -lift
    }

    /// How much of `host` the system's guide has the keyboard cover.
    private func covers(_ host: UIView) -> CGFloat { host.bounds.maxY - host.keyboardLayoutGuide.layoutFrame.minY }
}

/// Stands where the system's guide has the top of the keyboard and says when that moves, which nothing else
/// does while a finger holds the keyboard.
private final class SystemTopMark: UIView {
    private let onMove: () -> Void

    init(onMove: @escaping () -> Void) {
        self.onMove = onMove
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        isUserInteractionEnabled = false
        isHidden = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var center: CGPoint {
        didSet { if center.y != oldValue.y { onMove() } }
    }
}

extension UIView {
    private static var keyboardTopGuideKey: UInt8 = 0

    /// The keyboard's drawn top edge, see `KeyboardTopGuide`; use it wherever content stands on the keyboard.
    var keyboardTopAnchor: NSLayoutYAxisAnchor { keyboardTopGuide.topAnchor }

    var keyboardTopGuide: KeyboardTopGuide {
        if let guide = objc_getAssociatedObject(self, &Self.keyboardTopGuideKey) as? KeyboardTopGuide {
            return guide
        }
        let guide = KeyboardTopGuide()
        guide.install(in: self)
        objc_setAssociatedObject(self, &Self.keyboardTopGuideKey, guide, .OBJC_ASSOCIATION_RETAIN)
        return guide
    }
}
