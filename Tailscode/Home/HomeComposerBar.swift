import TailscodeCore
import UIKit

@MainActor
protocol HomeComposerBarDelegate: AnyObject {
    func homeComposer(_ bar: HomeComposerBar, didSend text: String)
    func homeComposerDidBeginEditing(_ bar: HomeComposerBar)
    /// The destination chip was tapped while it opens a chooser rather than a menu: the host
    /// presents the sheet that asks where the chat should start.
    func homeComposerDidTapDestination(_ bar: HomeComposerBar)
    func homeComposerTextDidChange(_ text: String)
    /// The switch was thrown. Which lane it landed in is already on the bar; what the lane means —
    /// where the words go, which memory aims them, which draft comes back — is the host's.
    func homeComposerDidToggleLane(_ bar: HomeComposerBar)
    /// Built when the attach menu opens, so it always reflects what the aim can actually accept.
    func homeComposerAttachOptions() -> [UIMenuElement]
    func homeComposerDidPasteThings(_ providers: [NSItemProvider])
    func homeComposerDidPasteLargeText(_ text: String)
    func homeComposerDidLongPressSend(from view: UIView)
    /// The bolt or ⌘K: the quick ask's actions are asked for.
    func homeComposerDidSummonActions(_ bar: HomeComposerBar)
    /// One of the pills the person put over the box was pressed.
    func homeComposer(_ bar: HomeComposerBar, didPress item: BarItem, from chip: ChatChip)
    func homeComposerDidAskToEditBar(_ bar: HomeComposerBar)
}

/// Home's docked prompt box: one line of glass holding the words and their buttons, and over it the
/// pills that say what the message is, where it goes and what will answer it (`HomePills`), the way a
/// chat's strip stands over a chat's box. No session exists until the user commits a message, so
/// aiming and typing cost the server nothing.
///
/// The lanes are one box because they differ by one fact. A chat is started in a project; a
/// question is not started anywhere — so the switch takes the project half off the destination
/// pill, hands the model pill the ask's own memory, and changes what the empty box says. Nothing
/// else about the bar moves: the same keys send it, the same paperclip fills it, the same hold on
/// Send sharpens it. A summoned sheet would have had to teach all of that again.
@MainActor
final class HomeComposerBar: UIView, UITextViewDelegate, UIGestureRecognizerDelegate {
    weak var delegate: HomeComposerBarDelegate?

    private let bar = Theme.Glass.view(interactive: false)
    /// What the message is, where it goes and who answers, over the box.
    let pills = HomePills()
    var dialPill: ModelDialPill { pills.dial }
    private let textView = PastingTextView()
    private let placeholder = UILabel()
    private let sendButton = UIButton(type: .system)
    private lazy var sendWork = ButtonWorkMark(
        on: sendButton, pointSize: 13, tint: Theme.Color.onAccent)
    private let attachButton = UIButton(type: .system)
    private let enhanceBadge = UIImageView()
    private var heightConstraint: NSLayoutConstraint!
    private lazy var ink = ComposerInk(textView: textView)
    private let fade = ComposerEdgeFade()
    /// One line of everything, or the words over a row of the buttons.
    private var shape = PromptShape.line
    private var seats = ComposerSeats()
    private var lastMeasuredWidth: CGFloat = 0
    private(set) var isSending = false
    private var sendLook: SendLook?
    private let auraHost = UIView()
    private lazy var aura = ComposerAura(around: auraHost, cornerRadius: ComposerSeats.radius)
    /// The keyboard the box is written on, with the levels on it.
    private(set) lazy var keys = PowerKeyboard(of: textView)
    private(set) lazy var dictation = DictationController(host: self, key: "home-\(ObjectIdentifier(self).hashValue)")

    /// Which lane the box is in. Setting it draws the switch and the placeholder; everything the
    /// lane implies about aim, drafts and destination belongs to the host.
    private(set) var lane: QuickAskLane = .chat

    var ultracodeEffort: String? {
        didSet { refreshAura() }
    }

    /// Whether ultracode is visibly on, offered outward so the presence orb can wear the rainbow
    /// the moment the word is typed.
    var auraIsActive: Bool { aura.tier == .top }
    var onAuraChanged: (() -> Void)?

    /// Whether the paperclip is offered at all. A lane that cannot carry a picture must not show
    /// an affordance that does nothing.
    var showsAttach = false {
        didSet {
            guard showsAttach != oldValue else { return }
            attachButton.isHidden = !showsAttach
            applyLayout()
            updateHeight()
        }
    }

    /// Whether a take's status line stands in the box, and whether it has the row under the words, which
    /// makes the box a page for as long as the line is there.
    private var statusShown = false
    private var statusHoldsRow = false

    /// Whether the host has a model and an effort to offer. Without either there is nothing to show.
    private var showsDial = false {
        didSet {
            guard showsDial != oldValue else { return }
            dialPill.keys = showsDial ? keys : nil
            pills.offersDial = showsDial
        }
    }

    private func applyLayout() {
        seats.take(shape, attach: showsAttach)
        setNeedsLayout()
    }

    private var barWidth: CGFloat { bounds.width - 2 * Theme.Spacing.l }

    private var lineRoom: CGFloat {
        ComposerSeats.room(across: barWidth, attach: showsAttach, mic: dictation.button)
    }

    /// A picture handed over with no words is still a question, so a box with something in its
    /// strip is a box that can send. The strip belongs to whoever owns the attachments, which is
    /// why the fact is told rather than counted here.
    var carriesAttachments = false {
        didSet {
            guard carriesAttachments != oldValue else { return }
            updateSendButton()
        }
    }

    private func refreshAura() {
        let written = Ultracode.auraActive(effort: nil, draft: textView.text ?? "")
        let lit = written || Ultracode.auraActive(effort: ultracodeEffort, draft: "")
        let tier = PowerTier.read(effort: ultracodeEffort, summoned: lit)
        keys.isSummoned = written
        guard tier != aura.tier else { return }
        aura.wear(tier)
        onAuraChanged?()
    }

    /// Runs `change`, a pick of the level or a word that summons ultracode, and lets the box answer
    /// it as a pick is set to be answered (`ComposerAura.shifting`).
    @discardableResult
    func reacting<Result>(to change: () -> Result) -> Result {
        aura.shifting(box: self, level: { ultracodeEffort }, change)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        followSteering()
        backgroundColor = .clear

        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.layer.cornerRadius = ComposerSeats.radius
        bar.layer.cornerCurve = .continuous
        bar.clipsToBounds = true
        bar.isUserInteractionEnabled = false
        addSubview(bar)

        auraHost.translatesAutoresizingMaskIntoConstraints = false
        auraHost.isUserInteractionEnabled = false
        addSubview(auraHost)
        aura.keyboard = keys

        buildPills()
        textView.font = Theme.Ramp.font(.answer)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 1, left: 0, bottom: 1, right: 0)
        textView.textContainer.lineFragmentPadding = 0
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        textView.autocorrectionType = .yes
        textView.spellCheckingType = .yes
        textView.inlinePredictionType = .yes
        textView.isScrollEnabled = true
        textView.delegate = self
        textView.onPasteThings = { [weak self] providers in
            self?.delegate?.homeComposerDidPasteThings(providers)
        }
        textView.translatesAutoresizingMaskIntoConstraints = false

        placeholder.text = shownPlaceholder
        placeholder.font = Theme.Ramp.font(.answer)
        placeholder.textColor = Theme.Color.tertiaryLabel
        placeholder.translatesAutoresizingMaskIntoConstraints = false

        attachButton.setImage(
            UIImage(
                systemName: "plus",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)),
            for: .normal)
        attachButton.tintColor = Theme.Color.secondaryLabel
        attachButton.translatesAutoresizingMaskIntoConstraints = false
        attachButton.showsMenuAsPrimaryAction = true
        attachButton.isHidden = true
        attachButton.menu = UIMenu(
            title: String(localized: "Attach"),
            children: [
                UIDeferredMenuElement.offered { [weak self] completion in
                    completion(self?.delegate?.homeComposerAttachOptions() ?? [])
                }
            ])
        attachButton.accessibilityLabel = String(localized: "Attach")

        sendButton.configuration = Theme.Glass.buttonConfiguration()
        sendButton.translatesAutoresizingMaskIntoConstraints = false
        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)
        let longPress = UILongPressGestureRecognizer(
            target: self, action: #selector(sendLongPressed))
        longPress.minimumPressDuration = 0.35
        sendButton.addGestureRecognizer(longPress)

        enhanceBadge.image = UIImage(
            systemName: "sparkles",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .bold))
        enhanceBadge.tintColor = Theme.Color.onAccent
        enhanceBadge.backgroundColor = Theme.Color.accent
        enhanceBadge.contentMode = .center
        enhanceBadge.layer.cornerRadius = 8
        enhanceBadge.layer.borderWidth = 1.5
        enhanceBadge.layer.borderColor = Theme.Color.background.cgColor
        enhanceBadge.alpha = 0
        enhanceBadge.isUserInteractionEnabled = false
        enhanceBadge.translatesAutoresizingMaskIntoConstraints = false

        [pills, attachButton, textView, placeholder, sendButton, enhanceBadge]
            .forEach(addSubview)
        let mic = dictation.button
        addSubview(mic)
        insertSubview(dictation.edge, aboveSubview: auraHost)

        heightConstraint = textView.heightAnchor.constraint(equalToConstant: ComposerSeats.oneLine)
        NSLayoutConstraint.activate([
            auraHost.topAnchor.constraint(equalTo: bar.topAnchor),
            auraHost.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            auraHost.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            auraHost.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            pills.topAnchor.constraint(equalTo: topAnchor),
            pills.leadingAnchor.constraint(equalTo: leadingAnchor),
            pills.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.topAnchor.constraint(equalTo: pills.bottomAnchor, constant: 2 * Theme.Spacing.xs),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.s),

            heightConstraint,

            dictation.edge.topAnchor.constraint(equalTo: bar.topAnchor),
            dictation.edge.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            dictation.edge.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            dictation.edge.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            placeholder.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 2),
            placeholder.trailingAnchor.constraint(lessThanOrEqualTo: textView.trailingAnchor),

            enhanceBadge.widthAnchor.constraint(equalToConstant: 16),
            enhanceBadge.heightAnchor.constraint(equalToConstant: 16),
            enhanceBadge.centerXAnchor.constraint(equalTo: sendButton.trailingAnchor, constant: -1),
            enhanceBadge.centerYAnchor.constraint(equalTo: sendButton.topAnchor, constant: 1),
        ])

        seats.make(
            ComposerSeats.Parts(
                bar: bar, words: textView, placeholder: placeholder, attach: attachButton, mic: mic, send: sendButton))
        applyLayout()

        let focusTap = UITapGestureRecognizer(target: self, action: #selector(focusInput))
        focusTap.cancelsTouchesInView = false
        focusTap.delegate = self
        addGestureRecognizer(focusTap)

        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: HomeComposerBar, _) in
            view.enhanceBadge.layer.borderColor = Theme.Color.background.cgColor
        }
        registerForTraitChanges(
            [UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self, UITraitPreferredContentSizeCategory.self]
        ) { (view: HomeComposerBar, _) in
            view.paintInk(force: true)
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: HomeComposerBar, _) in
            view.seats.breathe()
            view.updateHeight()
        }

        updateSendButton()
    }

    /// The lane is a pill rather than a `UISwitch`: it stands in a row of pills, it is thrown with the
    /// same tap the pills beside it answer, and a pill can wear the accent outright. With more than two
    /// lanes the tap is a walk rather than a toggle, and the swipe on the box is the same walk with a
    /// direction.
    private func buildPills() {
        pills.onLane = { [weak self] in self?.laneTapped() }
        pills.onDestination = { [weak self] in
            guard let self else { return }
            self.delegate?.homeComposerDidTapDestination(self)
        }
        pills.onActions = { [weak self] in self?.summonActions() }
        pills.onItem = { [weak self] item, chip in
            guard let self else { return }
            self.delegate?.homeComposer(self, didPress: item, from: chip)
        }
        pills.onEdit = { [weak self] in
            guard let self else { return }
            self.delegate?.homeComposerDidAskToEditBar(self)
        }

        let pan = UIPanGestureRecognizer(target: self, action: #selector(composerLanePan))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
    }

    /// The lanes this client draws. A picture is a lane wherever this device knows a machine that
    /// can paint — which is not a setting and never was — so the walk is four wide the moment a
    /// renderer is known and three when none is, and the switch never offers a door that opens on
    /// nothing.
    static var offeredLanes: [QuickAskLane] {
        QuickAskLane.offered(imaging: ImageStudio.paints)
    }

    private func laneTapped() {
        setLane(lane.advanced(by: 1, among: Self.offeredLanes), animated: true)
        Theme.Haptics.selection()
        delegate?.homeComposerDidToggleLane(self)
    }

    /// The flip as a gesture: the bar follows the finger with weight, commits a lane once the drag
    /// is deliberate, lands with the selection haptic, and springs home. The arithmetic — how far
    /// commits, how much the bar follows, how far it leans — is Core's, so the feel is one fact.
    /// After a commit the baseline resets, so one long drag can walk more than one lane.
    @objc private func composerLanePan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: self).x
        switch gesture.state {
        case .changed:
            lean(CGAffineTransform(
                translationX: ComposerLaneSwipe.offset(for: translation), y: 0))
            guard
                let next = ComposerLaneSwipe.landed(
                    lane, translation: translation, among: Self.offeredLanes)
            else {
                return
            }
            gesture.setTranslation(.zero, in: self)
            setLane(next, animated: true)
            Theme.Haptics.selection()
            delegate?.homeComposerDidToggleLane(self)
        case .ended, .cancelled, .failed:
            UIView.animate(
                withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.7,
                initialSpringVelocity: 0.4, options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.lean(.identity)
            }
        default:
            break
        }
    }

    /// The whole bar leans as one body — the pills, the glass, the words, the buttons — because a
    /// background sliding out from under its own text reads as breakage, not weight.
    private func lean(_ transform: CGAffineTransform) {
        for view in [pills, bar, auraHost, textView, placeholder, sendButton, attachButton, dictation.button] {
            view.transform = transform
        }
    }

    /// Only a clearly horizontal drag is a lane flip — a vertical one belongs to the scroll
    /// behind the bar and to the text view's own scrolling.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(gesture)
        }
        let velocity = pan.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y) * 1.5
    }

    @objc private func summonActions() { delegate?.homeComposerDidSummonActions(self) }

    /// Thrown by hand or restored on launch — the same drawing either way, and the animation is
    /// the only difference, because a bar that pops into its lane while the screen is being built
    /// is a bar that looks like it changed its mind.
    func setLane(_ next: QuickAskLane, animated: Bool) {
        guard lane != next else { return }
        lane = next
        guard animated else {
            pills.show(lane)
            updateSendButton()
            placeholder.text = shownPlaceholder
            return
        }
        UIView.transition(with: placeholder, duration: 0.22, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.placeholder.text = self.shownPlaceholder
        }
        pills.show(lane, animated: true)
        UIView.animate(
            withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.62, initialSpringVelocity: 0.6,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.updateSendButton()
            self.layoutIfNeeded()
        }
    }

    /// - Parameter opensChooserOnTap: a tap asks the host where the chat should start, and the menu
    ///   of recent folders stays behind a long press; the other lanes keep their menu as the tap.
    /// - Parameter spoken: what a screen reader says it is, where that is not where a chat goes.
    func setContext(
        icon: UIImage?, title: String, menu: UIMenu, opensChooserOnTap: Bool = false, spoken: String? = nil
    ) {
        pills.setDestination(
            icon: icon, title: title,
            spoken: spoken ?? (lane == .ask
                ? String(localized: "Asking: \(title)") : String(localized: "Chat destination: \(title)")),
            menu: menu, opensChooser: opensChooserOnTap)
    }

    /// Passing no content hides the pill entirely — a backend without model selection or effort
    /// must not show an affordance that does nothing.
    func setDial(_ content: ModelDialPill.Content?) {
        guard let content else {
            showsDial = false
            return
        }
        dialPill.content = content
        showsDial = true
    }

    /// Locks input while the session is being created; the text stays put so
    /// a failed create loses nothing.
    func setSending(_ sending: Bool) {
        guard isSending != sending else { return }
        isSending = sending
        textView.isEditable = !sending
        pills.isEnabled = !sending
        attachButton.isEnabled = !sending
        updateSendButton()
    }

    func clearText() {
        textView.text = ""
        textViewDidChange(textView)
    }

    var currentText: String { trimmed }

    /// Exactly what is in the bar, indentation and trailing newlines included. A draft stashed on
    /// the way to another destination has to come back as the keystrokes it was, not as the message
    /// `currentText` would have sent.
    var rawText: String { textView.text }

    /// Puts text in the bar without asking for the keyboard: handing back what was left unsent is
    /// not the same gesture as starting to type.
    func setText(_ text: String) {
        textView.text = text
        textViewDidChange(textView)
        resyncKeyboard()
    }

    /// Words landed in the box by a starter or an enhancement: the caret goes to their end and the
    /// keyboard comes up, because the sentence is half-written and the person finishes it.
    func setDraft(_ text: String, focus: Bool) {
        setText(text)
        if focus { textView.becomeFirstResponder() }
    }

    /// Words an action wrote, with the caret where its template left room, counted in characters.
    func setDraft(_ text: String, caret: Int, focus: Bool) {
        setDraft(text, focus: focus)
        let at = text.index(text.startIndex, offsetBy: min(max(caret, 0), text.count))
        textView.selectedRange = NSRange(location: text.utf16.distance(from: text.startIndex, to: at), length: 0)
    }

    func insertText(_ text: String) {
        if let selection = textView.selectedTextRange {
            textView.replace(selection, withText: text)
        } else {
            textView.text = (textView.text ?? "") + text
        }
        textViewDidChange(textView)
        resyncKeyboard()
    }

    func deleteSelection() {
        guard let selection = textView.selectedTextRange, !selection.isEmpty else { return }
        textView.replace(selection, withText: "")
        textViewDidChange(textView)
        resyncKeyboard()
    }

    /// The Send button, so the enhance deck can grow out of and retract into it.
    var sendControlAnchor: UIView { sendButton }

    func triggerSend() { sendTapped() }

    /// ⌘Return sends however Return itself is set, because a hardware keyboard's send must not
    /// depend on the software keyboard's preference.
    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(
                title: String(localized: "Send"), action: #selector(sendTapped), input: "\r",
                modifierFlags: .command, propertyList: nil),
            UIKeyCommand(
                title: String(localized: "Actions"), action: #selector(summonActions), input: "k",
                modifierFlags: .command, propertyList: nil),
        ]
    }

    /// Fades in a small sparkle on the send button when refined prompts are waiting, so the
    /// hold-to-enhance gesture is discoverable.
    func setEnhanceHint(_ visible: Bool) {
        let target: CGFloat = visible ? 1 : 0
        guard enhanceBadge.alpha != target else { return }
        sendButton.accessibilityHint =
            visible ? String(localized: "Hold to enhance your prompt") : nil
        if visible {
            enhanceBadge.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
            UIView.animate(
                withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.5
            ) {
                self.enhanceBadge.alpha = 1
                self.enhanceBadge.transform = .identity
            }
        } else {
            UIView.animate(withDuration: 0.2) { self.enhanceBadge.alpha = 0 }
        }
    }

    /// Has the keyboard and the levels on it made before the box on `screen` is tapped.
    func readyKeyboard(on screen: UIViewController) {
        KeyboardWarmth.ready(self, on: screen) { [weak self] in
            guard let self, !self.textView.isFirstResponder else { return }
            self.keys.ready()
        }
    }

    func focus() {
        textView.becomeFirstResponder()
    }

    func unfocus() {
        textView.resignFirstResponder()
    }

    var isEditing: Bool { textView.isFirstResponder }

    var isEditingText: Bool { textView.isFirstResponder }

    #if DEBUG
        var tourText: String { textView.text }

        func tourSetText(_ text: String) { setText(text) }
    #endif

    @objc private func focusInput() { textView.becomeFirstResponder() }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
        guard let view = touch.view else { return true }
        return !(view is UIControl) && !view.isDescendant(of: pills)
    }

    /// The bar is the box and its pills, a finger's reach past each, and none of the board that shows
    /// beside the pills.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if pills.point(inside: convert(point, to: pills), with: event) { return true }
        return bounds.contains(point) && point.y >= bar.frame.minY - Theme.Spacing.xs
    }

    private var trimmed: String {
        textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether anything but spaces and new lines is in the box, read without copying the draft:
    /// Send asks on every key.
    private var holdsWords: Bool {
        (textView.text ?? "").unicodeScalars.contains { !Self.blank.contains($0) }
    }

    private static let blank = CharacterSet.whitespacesAndNewlines

    /// Programmatic `text` mutations while the keyboard is up leave its autocorrect context
    /// pointing at stale content, which shows up as auto-correction silently stopping.
    private func resyncKeyboard() {
        guard textView.isFirstResponder else { return }
        textView.reloadInputViews()
    }

    private struct SendLook: Equatable {
        let lane: QuickAskLane
        let holdsWords: Bool
        let isLocked: Bool
        let isSending: Bool
    }

    /// The send control wears the lane: a lane that spends another machine's card wears that
    /// lane's own face and is named Render — a wrong-lane send has to be impossible to miss before
    /// the press, not after it.
    ///
    /// Touched only when its look changes: a button given its glass again fades it in anew.
    private func updateSendButton() {
        let hasText = holdsWords || dictation.holdsWords || carriesAttachments
        let live = hasText || isSending
        let locked = hasText && isLocked
        let look = SendLook(lane: lane, holdsWords: hasText, isLocked: locked, isSending: isSending)
        guard look != sendLook else { return }
        sendLook = look
        var config = Theme.Glass.buttonConfiguration(prominent: live)
        config.cornerStyle = .capsule
        config.image = isSending
            ? nil
            : UIImage(
                systemName: locked ? SendFace.locked.symbol : lane.needsRenderer ? lane.symbol : "arrow.up",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: lane.needsRenderer ? 13 : 15, weight: .bold))
        sendButton.configuration = config
        sendWork.show(isSending, on: sendButton)
        sendButton.isEnabled = hasText && !isSending
        sendButton.accessibilityLabel = locked ? SendFace.locked.spoken : lane.sendLabel
    }

    /// Whether a send from this lane needs Pro. A picture the cloud paints is counted and never asks for it.
    private var isLocked: Bool {
        SteerGate.showsLock && !(lane == .image && ImageStudio.awake?.slot.paintsInCloud == true)
    }

    /// The send control, where the Pro sheet grows from when a send needs Pro.
    var sendControl: UIView { sendButton }

    /// What the empty box says at rest: that watching is free once the Pro week is spent, how much of the week is used
    /// while it runs, otherwise the lane's own sentence.
    private var shownPlaceholder: String {
        guard !lane.needsRenderer else { return lane.placeholder }
        if SteerGate.showsLock { return ProSteering.lockedHint }
        if let used = ProAccess.shared.proWeekDaysUsed { return ProWeek.progressText(used: used) }
        return lane.placeholder
    }

    /// Redraws the lock and the resting sentence when Pro, the week or the demo world changes.
    private func followSteering() {
        NotificationCenter.default.addObserver(
            self, selector: #selector(steeringChanged), name: ProAccess.didChange, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(steeringChanged), name: ConnectionController.didChange, object: nil)
        placeholder.adjustsFontSizeToFitWidth = true
        placeholder.minimumScaleFactor = 0.72
    }

    @objc private func steeringChanged() {
        if !dictation.isOpen { placeholder.text = shownPlaceholder }
        textView.accessibilityHint = isLocked ? ProSteering.lockedHint : nil
        updateSendButton()
    }

    /// A send the lock held back: the lock nods once and the Pro sheet takes over.
    func refuseSend() {
        Theme.Haptics.tap()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        sendButton.imageView?.addSymbolEffect(.bounce, options: .nonRepeating)
    }

    @objc private func sendTapped() {
        if dictation.stopAndSend() { return }
        let text = trimmed
        guard !text.isEmpty || carriesAttachments, !isSending else { return }
        Theme.Haptics.send()
        delegate?.homeComposer(self, didSend: text)
    }

    @objc private func sendLongPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, !trimmed.isEmpty else { return }
        Theme.Haptics.tap()
        delegate?.homeComposerDidLongPressSend(from: sendButton)
    }

    func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        #if DEBUG
            FocusBench.mark("asked")
        #endif
        keys.ready()
        #if DEBUG
            FocusBench.mark("readied")
        #endif
        return true
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        #if DEBUG
            FocusBench.mark("began")
        #endif
        delegate?.homeComposerDidBeginEditing(self)
        #if DEBUG
            FocusBench.mark("told")
        #endif
    }

    func textView(
        _ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String
    ) -> Bool {
        if text == "\n", AppPreferences.sendOnReturn, dictation.stopAndSend() { return false }
        dictation.userWillEdit()
        ink.holdTypingInk()
        if PasteFold.folds(text) {
            delegate?.homeComposerDidPasteLargeText(text)
            return false
        }
        if text == "\n", AppPreferences.sendOnReturn, holdsWords {
            sendTapped()
            return false
        }
        ink.willEdit(range, with: text)
        return true
    }

    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
        paintInk()
        updateHeight(animated: true)
        dictation.boxDidChange()
        updateSendButton()
        reacting { refreshAura() }
        delegate?.homeComposerTextDidChange(textView.text)
    }

    /// The same ink a chat's box wears: code in the mono face, a path after an `@` in the accent,
    /// the power word in the aura's rainbow. A take being heard lights its own words.
    private func paintInk(force: Bool = false) {
        guard !dictation.isOpen else { return }
        ink.paint(force: force)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        fade.refresh(on: textView, overflows: overflows)
    }

    #if DEBUG
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { FocusBench.watch(textView, in: "home") }
        }
    #endif

    override func layoutSubviews() {
        super.layoutSubviews()
        aura.layout()
        if textView.bounds.width != lastMeasuredWidth {
            lastMeasuredWidth = textView.bounds.width
            updateHeight()
        }
        if !overflows { textView.settleAtTop() }
        fade.refresh(on: textView, overflows: overflows)
    }

    /// Whether the words run past the box, which is when the always-scrolling text view is let
    /// move.
    private var overflows = false

    /// As tall as the words up to six lines, a line arriving on the spring every prompt box
    /// grows on; past six the words scroll and fade into the edge they run past.
    private func updateHeight(animated: Bool = false) {
        let settled = bounds.width > 0
            ? ComposerSeats.settled(shape, words: textView.textStorage, room: lineRoom, holdsRow: statusHoldsRow) : shape
        let reshaped = settled != shape
        shape = settled
        let width = bounds.width > 0 ? (shape == .line ? lineRoom : ComposerSeats.page(across: barWidth)) : textView.bounds.width
        let natural = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let cap = CGFloat(ComposerLift.restingCap(lineHeight: Double(Theme.Ramp.font(.answer).lineHeight)))
        let height = CGFloat(
            ComposerLift.height(natural: Double(natural), cap: Double(cap), floor: Double(ComposerSeats.oneLine)))
        overflows = natural > height + 0.5
        if !overflows { textView.settleAtTop() }
        guard reshaped || abs(heightConstraint.constant - height) > 0.5 else { return }
        guard animated, window != nil, !UIAccessibility.isReduceMotionEnabled else {
            if reshaped { applyLayout() }
            heightConstraint.constant = height
            return
        }
        UIView.animate(
            withDuration: ComposerLift.response, delay: 0,
            usingSpringWithDamping: CGFloat(ComposerLift.damping), initialSpringVelocity: 0,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: {
                if reshaped { self.applyLayout() }
                self.heightConstraint.constant = height
                self.superview?.layoutIfNeeded()
            },
            completion: { _ in
                guard self.overflows else { return }
                self.textView.scrollRangeToVisible(self.textView.selectedRange)
            })
    }
}

extension HomeComposerBar: DictationComposerHost {
    var dictationTextView: UITextView { textView }
    var dictationPlaceholder: UIView { placeholder }
    var dictationBox: UIView { bar }
    var dictationSendControl: UIView { sendButton }

    var dictationPresenter: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }

    func dictationDidWrite() {
        textViewDidChange(textView)
        paintInk(force: true)
    }

    func dictationSend() { sendTapped() }

    func dictationSetListening(_ listening: Bool) {
        placeholder.text = listening && !dictation.drawsVoice ? DictationReading.listeningPlaceholder : shownPlaceholder
        UIView.animate(withDuration: 0.2) { self.auraHost.alpha = listening ? 0 : 1 }
        if !listening { paintInk(force: true) }
    }

    func dictationHeldWordsChanged() { updateSendButton() }

    func dictationShowStatus(_ status: DictationHintView, shown: Bool, sharesLine: Bool) {
        guard shown || status.superview === self else { return }
        if status.superview !== self {
            addSubview(status)
            NSLayoutConstraint.activate([
                status.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Theme.Spacing.l),
                status.centerYAnchor.constraint(equalTo: sendButton.centerYAnchor),
                status.trailingAnchor.constraint(
                    lessThanOrEqualTo: dictation.button.leadingAnchor, constant: -Theme.Spacing.s),
            ])
        }
        let holdsRow = shown && !sharesLine
        guard shown != statusShown || holdsRow != statusHoldsRow else { return }
        if shown, !statusShown { UIView.performWithoutAnimation { layoutIfNeeded() } }
        statusShown = shown
        statusHoldsRow = holdsRow
        attachButton.isUserInteractionEnabled = !shown
        DictationSeat.move {
            self.updateHeight()
            self.superview?.layoutIfNeeded()
        }
        DictationSeat.trade(shown ? attachButton : status, for: shown ? status : attachButton)
    }
}
