import CodingAgentKit
import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

/// A shell on the machine a chat runs on, opened from that chat.
///
/// The shell is the server's, which is why a phone can have one at all: this screen draws what
/// the server sends and sends back what is typed. It is pushed like any other screen, so the
/// swipe that goes back goes back, and leaving it lets go of nothing: the shell, its folder and
/// its scrollback are there when it is opened again.
final class TerminalViewController: UIViewController {
    private let session: TerminalSession
    /// The reveal that brought this screen over its chat, which plays itself backwards to leave.
    weak var reveal: TerminalReveal?
    private let caption = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let status = UIStackView()
    let terminal = PhoneTerminalView(frame: .zero)
    private var underStatus: NSLayoutConstraint?
    private var underBar: NSLayoutConstraint?
    private var statusShown: Bool?
    lazy var sideBar = TerminalSideBar(
        actions: .init(
            paste: { [weak self] in self?.terminal.paste(nil) },
            hideKeyboard: { [weak self] in self?.view.endEditing(true) }))

    init(session: TerminalSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Terminal")
        explain(.terminal)
        navigationItem.largeTitleDisplayMode = .never
        if reveal != nil {
            navigationItem.backAction = UIAction { [weak self] _ in self?.reveal?.close() }
        }
        caption.font = Theme.Ramp.font(.panelFootnote)
        caption.adjustsFontForContentSizeCategory = true
        caption.textColor = Theme.Color.secondaryLabel
        caption.lineBreakMode = .byTruncatingMiddle
        caption.numberOfLines = 2
        spinner.hidesWhenStopped = true
        status.axis = .horizontal
        status.alignment = .center
        status.spacing = Theme.Spacing.s
        status.addArrangedSubview(spinner)
        status.addArrangedSubview(caption)
        status.translatesAutoresizingMaskIntoConstraints = false
        terminal.translatesAutoresizingMaskIntoConstraints = false
        terminal.inset = Theme.Spacing.m
        terminal.setTextSize(TerminalTextSize.points(compact: traitCollection.horizontalSizeClass == .compact))
        terminal.onPointsChanged = { points in TerminalTextSize.store(points) }
        view.addSubview(status)
        view.addSubview(terminal)
        underStatus = terminal.topAnchor.constraint(equalTo: status.bottomAnchor, constant: Theme.Spacing.xs)
        underBar = terminal.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        NSLayoutConstraint.activate([
            status.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.s),
            status.leadingAnchor.constraint(
                equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.m),
            status.trailingAnchor.constraint(
                lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.m),
            terminal.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            terminal.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            terminal.bottomAnchor.constraint(equalTo: view.keyboardTopAnchor),
        ])
        FloatingVideoRoom.keep(above: terminal.bottomAnchor, in: self)
        recolour()
        terminal.session = session
        session.onChange { [weak self] in
            DispatchQueue.main.async { self?.restate() }
        }
        session.onDirty { [weak self] in
            DispatchQueue.main.async { self?.terminal.requestFrame() }
        }
        restate()
        NotificationCenter.default.addObserver(
            self, selector: #selector(recolour), name: ThemeSelection.didChange, object: nil)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.recolour() }
        VerticalBar.observe(self) { terminal in terminal.applyTerminalSideBar() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        applyTerminalSideBar()
        terminal.requestFrame()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("terminal", feature: true)
        if let navigationController { terminal.yield(to: navigationController.backSwipes) }
        if reveal?.isMoving != true { takeFocus() }
        terminal.requestFrame()
    }

    /// The shell takes the keys and brings the keyboard up, once the screen has come to rest.
    func takeFocus() { terminal.becomeFirstResponder() }

    /// Whether it is being typed into.
    var hasFocus: Bool { terminal.isFirstResponder }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        reveal?.terminalLeft(self)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        terminal.resignFirstResponder()
        logTimings()
        if let navigationController, navigationController.topViewController !== self {
            navigationController.setToolbarHidden(true, animated: animated)
        }
    }

    /// What the shell kept this device waiting for, written each time the screen is left, so a
    /// terminal that feels slow can be told apart as a slow network or a slow screen.
    func logTimings() {
        MidgarLog.info("terminal \(session.timings.line)", category: .performance)
    }

    @objc private func recolour() {
        TerminalDesk.recolour()
        let colors = TerminalDesk.colors
        view.backgroundColor = UIColor(
            red: CGFloat((colors.background >> 16) & 0xff) / 255,
            green: CGFloat((colors.background >> 8) & 0xff) / 255,
            blue: CGFloat(colors.background & 0xff) / 255, alpha: 1)
        terminal.canvas = colors.background
    }

    /// The program in front names the screen and where it stands goes under it, in the bar; the
    /// line over the shell is only for what keeps it from being a live shell, with a spinner
    /// while that is being waited out.
    private func restate() {
        let reading = session.reading
        navigationItem.title = reading.job ?? reading.shell ?? String(localized: "Terminal")
        let live = reading.phase == .live
        let waiting = reading.phase == .opening || reading.phase == .reconnecting
        if waiting { spinner.startAnimating() } else { spinner.stopAnimating() }
        caption.text = reading.caption
        caption.textColor = reading.phase == .reconnecting ? Theme.Color.warning : Theme.Color.secondaryLabel
        let showsStatus: Bool
        if #available(iOS 26.0, *) {
            navigationItem.subtitle = live ? Self.whereabouts(reading) : nil
            showsStatus = !live
        } else {
            showsStatus = true
        }
        guard statusShown != showsStatus else { return }
        statusShown = showsStatus
        status.isHidden = !showsStatus
        (showsStatus ? underBar : underStatus)?.isActive = false
        (showsStatus ? underStatus : underBar)?.isActive = true
        if view.window != nil {
            UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() }
        }
    }

    private static func whereabouts(_ reading: TerminalReading) -> String {
        guard let directory = reading.directory else { return reading.server }
        return String(localized: "\(TerminalFollow.shortened(directory)) on \(reading.server)")
    }

    /// Draws the first frame while the reveal still has the screen, so the shell is already there
    /// when the chat finishes dissolving.
    func showFirstFrame() {
        view.layoutIfNeeded()
        terminal.requestFrame()
    }

    /// What the screen and the caption hold, for a check that has no eyes.
    var screenText: String { session.screen?.text ?? "" }

    /// Types as a person would, for a staged launch.
    func stage(_ text: String) {
        session.type(text)
    }
}

/// The terminal's picture with a phone's keyboard and fingers.
///
/// The keyboard on screen types through the text system, with a row above it for the keys it
/// lacks; a hardware keyboard's arrows, Escape, Tab and Control go to the terminal as keys. One
/// finger dragged scrolls, which a full-screen program hears as its own scrolling; a finger held
/// still and then moved selects, and lifting it offers Copy.
final class PhoneTerminalView: TerminalMetalView, UIKeyInput, UITextInputTraits, UIEditMenuInteractionDelegate {
    private let bar = TerminalKeyBar()
    private var scrolled: CGFloat = 0
    private let scroll = UIPanGestureRecognizer()
    private var yielded: [ObjectIdentifier] = []
    private var travelled: CGFloat = 0
    private var glide: CADisplayLink?
    private var glideSpeed: CGFloat = 0
    private var glidePoint: CGPoint = .zero
    private var pinchStart: CGFloat = 0
    private(set) var textPoints: CGFloat = 12
    /// Told the size the text settles on once a pinch lets go.
    var onPointsChanged: ((CGFloat) -> Void)?
    private lazy var editMenu = UIEditMenuInteraction(delegate: self)

    var autocorrectionType: UITextAutocorrectionType = .no
    var autocapitalizationType: UITextAutocapitalizationType = .none
    var spellCheckingType: UITextSpellCheckingType = .no
    var smartQuotesType: UITextSmartQuotesType = .no
    var smartDashesType: UITextSmartDashesType = .no
    var smartInsertDeleteType: UITextSmartInsertDeleteType = .no
    var keyboardType: UIKeyboardType = .asciiCapable
    var keyboardAppearance: UIKeyboardAppearance = .default

    private static let named: [UIKeyboardHIDUsage: TerminalKey] = [
        .keyboardUpArrow: .arrowUp, .keyboardDownArrow: .arrowDown, .keyboardLeftArrow: .arrowLeft,
        .keyboardRightArrow: .arrowRight, .keyboardEscape: .escape, .keyboardTab: .tab,
        .keyboardHome: .home, .keyboardEnd: .end, .keyboardPageUp: .pageUp, .keyboardPageDown: .pageDown,
        .keyboardDeleteForward: .delete, .keyboardF1: .function(1), .keyboardF2: .function(2),
        .keyboardF3: .function(3), .keyboardF4: .function(4), .keyboardF5: .function(5),
        .keyboardF6: .function(6), .keyboardF7: .function(7), .keyboardF8: .function(8),
        .keyboardF9: .function(9), .keyboardF10: .function(10), .keyboardF11: .function(11),
        .keyboardF12: .function(12),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "terminal.screen"
        isAccessibilityElement = true
        accessibilityTraits = .allowsDirectInteraction
        accessibilityLabel = String(localized: "Terminal")
        bar.onKey = { [weak self] key in self?.barKey(key) }
        addInteraction(editMenu)
        addGestureRecognizer(PressGesture(target: self, action: #selector(tapped)))
        scroll.addTarget(self, action: #selector(panned(_:)))
        scroll.maximumNumberOfTouches = 1
        addGestureRecognizer(scroll)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.35
        addGestureRecognizer(hold)
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched(_:))))
    }

    func setTextSize(_ points: CGFloat) {
        textPoints = points
        setFontSize(points)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        stopGlide()
        super.touchesBegan(touches, with: event)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stopGlide() }
    }

    override var accessibilityValue: String? {
        get { session?.screen?.text }
        set {}
    }

    override var canBecomeFirstResponder: Bool { true }
    override var inputAccessoryView: UIView? { bar }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became {
            showsFocus = true
            session?.focus(true)
        }
        return became
    }

    override func resignFirstResponder() -> Bool {
        showsFocus = false
        session?.focus(false)
        return super.resignFirstResponder()
    }

    var hasText: Bool { true }

    func insertText(_ text: String) {
        guard let session else { return }
        if bar.controlHeld, let letter = text.lowercased().first, text.count == 1 {
            bar.controlHeld = false
            session.press(TerminalKeyPress(key: .typing(letter), modifiers: .control, unshifted: letter))
            return
        }
        session.type(text.replacingOccurrences(of: "\n", with: "\r"))
    }

    func deleteBackward() {
        session?.press(TerminalKeyPress(key: .backspace))
    }

    func padPress(_ key: TerminalKeyBar.Key) { barKey(key) }

    private func barKey(_ key: TerminalKeyBar.Key) {
        switch key {
        case .press(let key):
            session?.press(TerminalKeyPress(key: key, modifiers: bar.controlHeld ? .control : []))
            bar.controlHeld = false
        case .text(let text):
            insertText(text)
        case .interrupt:
            bar.controlHeld = false
            session?.press(TerminalKeyPress(key: .typing("c"), modifiers: .control, unshifted: "c"))
        case .control:
            bar.controlHeld.toggle()
        case .paste:
            paste(nil)
        case .dismiss:
            _ = resignFirstResponder()
        }
    }

    private static func modifiers(_ flags: UIKeyModifierFlags) -> TerminalModifiers {
        var modifiers: TerminalModifiers = []
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.alternate) { modifiers.insert(.alt) }
        return modifiers
    }

    /// A hardware keyboard's named keys and anything held with Control are keys for the
    /// terminal; everything else is left to the text system, which turns it into text.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled: Set<UIPress> = []
        for press in presses {
            guard let session, let key = press.key, !key.modifierFlags.contains(.command) else {
                unhandled.insert(press)
                continue
            }
            let held = Self.modifiers(key.modifierFlags)
            if let named = Self.named[key.keyCode] {
                session.press(TerminalKeyPress(key: named, modifiers: held))
            } else if key.modifierFlags.contains(.control), let letter = key.charactersIgnoringModifiers.lowercased().first {
                var keys: TerminalModifiers = [.control]
                if held.contains(.shift) { keys.insert(.shift) }
                session.press(TerminalKeyPress(key: .typing(letter), modifiers: keys, unshifted: letter))
            } else {
                unhandled.insert(press)
            }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    @objc private func tapped() {
        stopGlide()
        if !isFirstResponder { _ = becomeFirstResponder() }
        session?.screen?.clearSelection()
        requestFrame()
    }

    /// Lets the navigation's back swipes go first: a sideways drag leaves the screen, and the
    /// scrolling drag begins only once a back swipe has been ruled out.
    func yield(to backSwipes: [UIGestureRecognizer]) {
        for swipe in backSwipes where !yielded.contains(ObjectIdentifier(swipe)) {
            yielded.append(ObjectIdentifier(swipe))
            scroll.require(toFail: swipe)
        }
    }

    /// A finger dragged is a wheel turned: whole rows are spent as the drag adds up to them, and
    /// a drag let go while moving keeps turning the wheel and slows the way a list does.
    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        let point = gesture.location(in: self)
        switch gesture.state {
        case .began:
            stopGlide()
            scrolled = 0
            travelled = 0
        case .changed:
            let now = gesture.translation(in: self).y
            turn(by: now - travelled, at: point)
            travelled = now
        case .ended:
            startGlide(speed: gesture.velocity(in: self).y, at: point)
        default:
            break
        }
    }

    private func turn(by distance: CGFloat, at point: CGPoint) {
        guard let session, let screen = session.screen else { return }
        scrolled += distance
        let rows = Int((-scrolled / rowHeight).rounded(.towardZero))
        guard rows != 0 else { return }
        scrolled += CGFloat(rows) * rowHeight
        let at = pixel(point)
        let bytes = screen.wheel(rows: rows, modifiers: [], x: at.x, y: at.y)
        if bytes.isEmpty {
            requestFrame()
        } else {
            session.send(bytes)
        }
    }

    private func startGlide(speed: CGFloat, at point: CGPoint) {
        stopGlide()
        guard abs(speed) > 240, !UIAccessibility.isReduceMotionEnabled else { return }
        glideSpeed = speed
        glidePoint = point
        let link = CADisplayLink(target: self, selector: #selector(glided(_:)))
        link.preferredFrameRateRange = MidgarFrameRate.motion.range()
        link.add(to: .main, forMode: .common)
        glide = link
    }

    private func stopGlide() {
        glide?.invalidate()
        glide = nil
        glideSpeed = 0
    }

    @objc private func glided(_ link: CADisplayLink) {
        let elapsed = CGFloat(max(link.targetTimestamp - link.timestamp, 1.0 / 120))
        turn(by: glideSpeed * elapsed, at: glidePoint)
        glideSpeed *= pow(0.9975, elapsed * 1000)
        if abs(glideSpeed) < 40 { stopGlide() }
    }

    /// Two fingers set the size of the text, a half point at a time, felt at each whole point;
    /// the size kept is the one the fingers leave.
    @objc private func pinched(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            stopGlide()
            pinchStart = textPoints
        case .changed:
            let wanted = (pinchStart * gesture.scale * 2).rounded() / 2
            let next = min(max(wanted, TerminalTextSize.smallest), TerminalTextSize.largest)
            guard next != textPoints else { return }
            if next.rounded(.down) != textPoints.rounded(.down) || next == TerminalTextSize.smallest
                || next == TerminalTextSize.largest
            {
                Theme.Haptics.selection()
            }
            setTextSize(next)
        case .ended, .cancelled:
            onPointsChanged?(textPoints)
        default:
            break
        }
    }

    @objc private func held(_ gesture: UILongPressGestureRecognizer) {
        guard let screen = session?.screen else { return }
        let point = gesture.location(in: self)
        let at = pixel(point)
        switch gesture.state {
        case .began:
            Theme.Haptics.selection()
            screen.select(.press, x: at.x, y: at.y)
            screen.select(.release, x: at.x, y: at.y)
            screen.select(.press, x: at.x, y: at.y)
        case .changed:
            screen.select(.drag, x: at.x, y: at.y)
        case .ended, .cancelled:
            screen.select(.release, x: at.x, y: at.y)
            editMenu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: point))
        default:
            break
        }
        requestFrame()
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(copy(_:)): return session?.screen?.hasSelection == true
        case #selector(paste(_:)): return UIPasteboard.general.hasStrings
        case #selector(selectAll(_:)): return session != nil
        default: return false
        }
    }

    override func copy(_ sender: Any?) {
        guard let text = session?.screen?.selectionText, !text.isEmpty else { return }
        UIPasteboard.general.string = text
        session?.screen?.clearSelection()
        requestFrame()
    }

    override func paste(_ sender: Any?) {
        guard let text = UIPasteboard.general.string else { return }
        session?.paste(text)
    }

    override func selectAll(_ sender: Any?) {
        session?.screen?.selectAll()
        requestFrame()
    }
}

extension UINavigationController {
    /// The system's back swipes: the one from the edge, and from iOS 26 the one across the content.
    var backSwipes: [UIGestureRecognizer] {
        var swipes = [interactivePopGestureRecognizer]
        if #available(iOS 26.0, *) { swipes.append(interactiveContentPopGestureRecognizer) }
        return swipes.compactMap { $0 }
    }
}

/// The size the terminal's text is set in: what a pinch last left, or the reading size scaled by
/// the person's text size.
enum TerminalTextSize {
    static let smallest: CGFloat = 8
    static let largest: CGFloat = 24
    private static let key = "tailscode.terminalPoints"

    static func points(compact: Bool) -> CGFloat {
        let kept = CGFloat(UserDefaults.standard.double(forKey: key))
        if kept >= smallest, kept <= largest { return kept }
        return UIFontMetrics(forTextStyle: .body).scaledValue(for: compact ? 12 : 13)
    }

    static func store(_ points: CGFloat) {
        UserDefaults.standard.set(Double(points), forKey: key)
    }
}
