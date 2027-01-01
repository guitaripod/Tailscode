import MidgarCore
import TailscodeCore
import UIKit

/// One composer's microphone: the control beside Send, the lit edge, the hint over the box, and the
/// take itself — from the touch that opens it to the words left in the box as one undo step. The
/// phone is in the hand, so the take is felt as well as seen: `listen` when it opens, `listenEnd`
/// when the words settle, a notch when a slide arms a cancel or a send.
@MainActor
final class DictationController: NSObject, UIGestureRecognizerDelegate {
    let button = DictationButton()
    let edge = DictationEdge()
    /// The voice across the box while a take's words wait for its end, laid over the words when
    /// first needed: a box set to show words as they are heard never makes one.
    private var builtRibbon: DictationRibbon?
    /// The line over the box, made when dictation first has something to say: most composers
    /// are never spoken into.
    private var builtHint: DictationHintView?
    private var hint: DictationHintView {
        if let builtHint { return builtHint }
        let hint = DictationHintView()
        hint.onUndo = { [weak self] in self?.undoDiscard() }
        hint.onReach = { [weak self] _ in self?.makeRoom() }
        builtHint = hint
        return hint
    }
    var vocabulary: () -> DictationVocabulary = { .empty }
    var callLive = false {
        didSet {
            guard callLive != oldValue else { return }
            if callLive { stopKeepingShown() }
            redraw(animated: true)
        }
    }

    private weak var host: (any DictationComposerHost)?
    private let key: String
    private let engines = DictationEngines.shared
    private var readiness: DictationReadiness?
    private var language: String?
    private var snapshot = DictationSnapshot.idle
    /// Whether the status line stands in the words' own place rather than in a row under them.
    private var statusSharesLine = false
    private var session: DictationSession?
    private var chain: Task<Void, Never>?
    private var follower: Task<Void, Never>?
    private var preparing: Task<Void, Never>?
    private var press = DictationPress()
    private var anchor = DictationInsertion(before: "", after: "")
    private var original = ""
    /// The box as it was before the take, which still holds a chip the take was spoken over.
    private var standing = NSAttributedString()
    private var originalSelection = NSRange(location: 0, length: 0)
    private var discarded: (text: String, caret: Int)?
    private var detached = false
    private var writing = false
    private var level = 0.0
    private nonisolated(unsafe) var displayLink: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var ending: DictationEnd?
    private var endingToken = 0
    private var pressOrigin = CGPoint.zero
    private var lastSettled = 0
    private var takes = 0
    private var openOnRelease = false
    private var lastSecond: Int?
    private var heardCount = 0
    /// How many bars of the ribbon have opened, by which the light round the box keeps time.
    private var beat = 0
    private var localArm: DictationArm?
    private var notice: DictationHint?
    private var noticeToken = 0
    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []
    private var staged = false
    private var lastInvite = DictationSendInvite.none
    private var clean = false
    private var wave = DictationWave()
    private var hasSunk = false
    private var glowToken = 0
    /// The lesson now standing in the box's one line, and when it began to.
    private var lesson: (text: String, since: CFTimeInterval)?
    /// Whether a held finger has begun to slide, which brings the lesson about sliding back.
    private var isSliding = false

    init(host: any DictationComposerHost, key: String) {
        self.host = host
        self.key = key
        super.init()
        let gesture = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        gesture.minimumPressDuration = 0
        gesture.allowableMovement = .greatestFiniteMagnitude
        gesture.delegate = self
        button.addGestureRecognizer(gesture)
        button.onActivate = { [weak self] in self?.toggleFromKeyboard() }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.stopKeepingShown() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.refresh() }
            },
            center.addObserver(forName: DictationPreferences.didChange, object: nil, queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.refresh() }
            },
            center.addObserver(forName: DictationEngines.didChange, object: nil, queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.refresh() }
            },
        ]
        redraw(animated: false)
        refresh()
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        displayLink?.invalidate()
    }

    var isOpen: Bool { session != nil && !detached }

    /// Whether the voice is drawn across the box, where its words would otherwise be.
    var drawsVoice: Bool { isOpen && clean }

    /// Whether a take holds words the box does not show yet, which a press of Send settles and sends.
    private(set) var holdsWords = false {
        didSet {
            guard holdsWords != oldValue else { return }
            host?.dictationHeldWordsChanged()
        }
    }

    /// Whether the press that opened the take could still be a tap or a hold: until it is one of them the box
    /// says nothing about how the take ends, and the key stays the microphone it was.
    private var isUndecided: Bool { isOpen && press.isDown && !press.isEngaged }

    var face: DictationFace {
        DictationFace.read(
            readiness: readiness, snapshot: seen, available: !callLive)
    }

    /// The take with what the hand already did laid over it: an engaged hold and a slid arm show
    /// and are felt at once, and the release decides from them rather than from the session's later
    /// word.
    private var seen: DictationSnapshot { snapshot.pressed(engaged: press.isEngaged, arm: localArm) }

    /// Asks the engine again: on appearing, coming back to the foreground, a language picked.
    func refresh() {
        let hint = host?.dictationTextView.textInputMode?.primaryLanguage
        Task { [weak self] in
            guard let self else { return }
            let (value, language) = await self.engines.readiness(hint: hint)
            guard self.preparing == nil else { return }
            self.readiness = value
            self.language = language
            self.redraw(animated: false)
        }
    }

    @objc private func pressed(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            pressOrigin = gesture.location(in: nil)
            down()
        case .changed:
            moved(gesture)
        case .ended:
            up()
        case .cancelled, .failed:
            openOnRelease = false
            act(press.abandon(at: CACurrentMediaTime()))
            settlePress()
        default:
            break
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { false }

    private func down() {
        if !isOpen, !face.isTakeable {
            openOnRelease = true
            return
        }
        act(press.down(at: CACurrentMediaTime(), listening: isOpen))
    }

    private func up() {
        if openOnRelease {
            openOnRelease = false
            pressedWhileNotReady()
            return
        }
        act(press.up(at: CACurrentMediaTime()))
        settlePress()
    }

    /// The finger is off the key: a take it left open says from here how a tap ends it.
    private func settlePress() {
        guard isOpen else { return }
        redraw(animated: true)
    }

    private func moved(_ gesture: UILongPressGestureRecognizer) {
        guard isOpen, press.isDown else { return }
        if !press.isEngaged { act(press.tick(at: CACurrentMediaTime())) }
        guard press.isEngaged, let send = host?.dictationSendControl else { return }
        let point = gesture.location(in: nil)
        noteSlide(abs(point.x - pressOrigin.x) > Self.slideNoticed)
        let overSend = send.bounds.insetBy(dx: -DictationSlide.sendSlop, dy: -DictationSlide.sendSlop)
            .contains(gesture.location(in: send))
        let arm = DictationSlide.arm(
            travelled: Double(point.x - pressOrigin.x), overSend: overSend,
            cancelDistance: DictationSlide.touchCancelDistance)
        setArm(arm)
    }

    private static let slideNoticed: CGFloat = 14

    private func noteSlide(_ sliding: Bool) {
        guard sliding != isSliding else { return }
        isSliding = sliding
        if sliding { lesson = nil }
        drawHint(face)
    }

    /// The hand slid to an arm: felt, struck and drawn at once, and told to the take after
    /// whatever it was already asked.
    private func setArm(_ arm: DictationArm) {
        guard let session, arm != seen.arm else { return }
        arm == .none ? Theme.Haptics.selection() : Theme.Haptics.notch()
        localArm = arm
        if !clean { render(anchor.compose(settled: snapshot.settled, heard: snapshot.heard), struck: arm == .cancel) }
        redraw(animated: true)
        enqueue { await session.setArm(arm) }
    }

    /// The keyboard's ⌃⇧D on an iPad: a press toggles, because a hardware key's release is not
    /// handed to the screen once the key was spent on a command.
    func toggleFromKeyboard() {
        if isOpen {
            stop(sending: false)
        } else if face.isTakeable {
            open(mode: .handsFree)
        } else {
            pressedWhileNotReady()
        }
    }

    /// Esc: an open take is thrown away.
    func escape() -> Bool {
        guard isOpen else { return false }
        cancel()
        return true
    }

    /// Whether Send was pressed during the take. Its end is heard twice, in either order, and may have been on
    /// its way already when Send was pressed, so whichever says it first has to know.
    private var sendsAtEnd = false

    /// Send pressed or Return sent while a take is open: settle the words, then send them.
    func stopAndSend() -> Bool {
        guard isOpen else { return false }
        stop(sending: true)
        return true
    }

    /// The person is about to change the box with their own hands: the take stops where it stands.
    func userWillEdit() {
        guard !writing else { return }
        guard isOpen else {
            boxEdited()
            return
        }
        stopKeepingShown(afterKeystroke: true)
    }

    private func act(_ action: DictationPress.Action) {
        switch action {
        case .open:
            open(mode: .handsFree)
            scheduleHoldTick()
        case .becomeHeld:
            guard let session else { return }
            Theme.Haptics.hold()
            redraw(animated: true)
            enqueue { await session.setMode(.held) }
        case .stop:
            switch localArm ?? snapshot.arm {
            case .cancel: cancel()
            case .send: stop(sending: true)
            case .none: stop(sending: false)
            }
        case .none: break
        }
    }

    /// A press that is still down when the threshold passes engages its hold.
    private func scheduleHoldTick() {
        DispatchQueue.main.asyncAfter(deadline: .now() + DictationPress.holdThreshold + 0.012) { [weak self] in
            guard let self else { return }
            self.act(self.press.tick(at: CACurrentMediaTime()))
        }
    }

    private func pressedWhileNotReady() {
        switch face {
        case .needsModel: prepareModel()
        case .blocked(let problem): presentBlocked(problem)
        case .preparing: Theme.Haptics.tap()
        default: break
        }
    }

    private func prepareModel() {
        guard preparing == nil, let language else { return }
        let recognizer = engines.recognizer
        Theme.Haptics.tap()
        readiness = .downloading(nil)
        redraw(animated: true)
        preparing = Task { [weak self] in
            do {
                for try await progress in recognizer.prepare(language: language) {
                    guard let self else { return }
                    self.readiness = .downloading(progress)
                    self.redraw(animated: false)
                }
                guard let self else { return }
                self.preparing = nil
                self.readiness = .ready
                Theme.Haptics.success()
                self.redraw(animated: true)
                self.button.pulse()
                MidgarLog.info("dictation: \(language) assets installed", category: .chat)
            } catch {
                guard let self else { return }
                self.preparing = nil
                self.readiness = .needsDownload(bytes: nil)
                Theme.Haptics.warning()
                self.say(DictationHint(text: DictationModelReading.failed, style: .warning))
                MidgarLog.error("dictation: asset install failed: \(error)", category: .chat)
            }
        }
    }

    private func presentBlocked(_ problem: DictationProblem) {
        Theme.Haptics.warning()
        guard let presenter = host?.dictationPresenter else { return }
        presenter.present(DictationBlockedViewController(problem: problem), animated: true)
    }

    private func open(mode: DictationMode) {
        guard let host, session == nil, let language else { return }
        let recognizer = engines.recognizer
        let textView = host.dictationTextView
        let text = textView.text ?? ""
        let selection = textView.selectedRange
        localArm = nil
        notice = nil
        let ns = text as NSString
        let start = min(selection.location, ns.length)
        let end = min(selection.location + selection.length, ns.length)
        anchor = DictationInsertion(before: ns.substring(to: start), after: ns.substring(from: end))
        original = text
        standing = NSAttributedString(attributedString: textView.textStorage)
        originalSelection = selection
        discarded = nil
        ending = nil
        detached = false
        lastSettled = 0
        takes += 1
        clean = !DictationPreferences.showsWordsLive
        wave = DictationWave()
        heardCount = 0
        beat = 0
        hasSunk = false
        lesson = nil
        isSliding = false
        button.isBesideRibbon = clean
        let session = DictationSession(
            capture: engines.capture(),
            recognizer: engines.demo ? recognizer : DictationEars.around(recognizer),
            language: language,
            vocabulary: engines.demo
                ? DictationDemoRecognizer.vocabulary
                : (DictationPreferences.usesChatWords ? vocabulary() : .empty),
            atStartOfBox: anchor.before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, take: takes)
        self.session = session
        snapshot = DictationSnapshot(phase: .waking, mode: mode, take: takes)
        level = 0
        Theme.Haptics.listen()
        host.dictationSetListening(true)
        redraw(animated: true)
        if clean { showRibbon(true) }
        startFrames()
        follower = Task { [weak self] in
            for await next in session.snapshots {
                self?.apply(next, from: session)
            }
        }
        let key = self.key
        enqueue {
            await DictationDesk.shared.claim(key, session: session)
            await session.open(mode: mode)
        }
        UIAccessibility.post(notification: .announcement, argument: DictationReading.announceOpen)
        MidgarLog.info("dictation: take \(takes) opened \(mode.rawValue) in \(language)", category: .chat)
    }

    private func apply(_ next: DictationSnapshot, from source: DictationSession) {
        guard source === session, !detached else { return }
        snapshot = next
        heardCount = next.wordCount
        if next.phase != .idle {
            holdsWords = clean && heardCount > 0
            if !clean { render(anchor.compose(settled: next.settled, heard: next.heard), struck: seen.arm == .cancel) }
        } else if let end = next.ended {
            land(DictationTake(text: next.settled, end: end), from: source, sending: false)
            return
        }
        redraw(animated: true)
    }

    private var baseAttributes: [NSAttributedString.Key: Any] {
        [
            .font: Theme.Ramp.font(.answer),
            .foregroundColor: Theme.Color.label,
        ]
    }

    private func render(_ composition: DictationComposition, struck: Bool) {
        guard let host else { return }
        let textView = host.dictationTextView
        let text = NSMutableAttributedString(string: composition.text, attributes: baseAttributes)
        text.addAttribute(
            .foregroundColor, value: Theme.Color.accent.withAlphaComponent(0.88), range: composition.heardUTF16)
        if struck {
            text.addAttributes(
                [.foregroundColor: Theme.Color.tertiaryLabel, .strikethroughStyle: NSUnderlineStyle.single.rawValue],
                range: composition.takeUTF16)
        }
        ChipSeats.seat(text, from: [NSAttributedString(attributedString: textView.textStorage), standing])
        let settled = composition.settled.utf16.count
        let dried = settled > lastSettled
        lastSettled = settled
        writing = true
        let write = {
            textView.attributedText = text
            textView.selectedRange = NSRange(location: composition.caretUTF16, length: 0)
            textView.typingAttributes = self.baseAttributes
        }
        if dried, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(
                with: textView, duration: 0.18, options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: write)
        } else {
            write()
        }
        writing = false
        host.dictationDidWrite()
        textView.scrollRangeToVisible(textView.selectedRange)
    }

    private func stop(sending: Bool) {
        guard let session, !detached else { return }
        if sending { sendsAtEnd = true }
        enqueue { [weak self] in
            let take = await session.finish(sending: sending)
            await MainActor.run { self?.land(take, from: session, sending: sending) }
        }
    }

    /// Throws the take away. What it showed is kept for Undo before the take is told, because its end is
    /// heard twice, by the answer here and by its last snapshot, in either order.
    private func cancel() {
        guard let session, !detached, let textView = host?.dictationTextView else { return }
        let shown = clean ? anchor.compose(settled: snapshot.words, heard: "").text : (textView.text ?? "")
        discarded = shown == original ? nil : (shown, shown.utf16.count)
        enqueue { [weak self] in
            _ = await session.cancel()
            await MainActor.run {
                guard let self, session === self.session else { return }
                self.restore(self.original, selection: self.originalSelection)
                self.finish(as: .discarded)
            }
        }
    }

    private func land(_ take: DictationTake, from source: DictationSession, sending: Bool) {
        guard source === session, let host else { return }
        builtRibbon?.isLeaving = true
        let sending = sending || sendsAtEnd
        var landed: DictationComposition?
        if take.text.isEmpty {
            restore(original, selection: originalSelection)
        } else {
            let composition = anchor.compose(settled: take.text, heard: "")
            commit(composition)
            landed = composition
        }
        finish(as: take.end)
        if clean, let landed {
            host.dictationTextView.scrollRangeToVisible(host.dictationTextView.selectedRange)
            glow(landed.takeUTF16)
        }
        let text = host.dictationTextView.text ?? ""
        if sending, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { host.dictationSend() }
    }

    /// The take's words as one undo step back to the box as it was before the take.
    private func commit(_ composition: DictationComposition) {
        guard let host else { return }
        let textView = host.dictationTextView
        let before = (original, originalSelection)
        let after = (composition.text, NSRange(location: composition.caretUTF16, length: 0))
        write(after.0, selection: after.1)
        registerUndo(on: textView, back: before, forward: after)
    }

    private func registerUndo(
        on textView: UITextView, back: (String, NSRange), forward: (String, NSRange)
    ) {
        guard let manager = textView.undoManager else { return }
        manager.registerUndo(withTarget: textView) { [weak self] view in
            MainActor.assumeIsolated {
                self?.write(back.0, selection: back.1)
                self?.registerUndo(on: view, back: forward, forward: back)
            }
        }
        manager.setActionName(DictationReading.undoActionName)
    }

    private func restore(_ text: String, selection: NSRange) {
        write(text, selection: selection)
    }

    /// Writes the whole box, every chip its words still hold in its place.
    func write(_ text: String, selection: NSRange) {
        guard let host else { return }
        let textView = host.dictationTextView
        writing = true
        let words = NSMutableAttributedString(string: text, attributes: baseAttributes)
        ChipSeats.seat(words, from: [NSAttributedString(attributedString: textView.textStorage), standing])
        textView.attributedText = words
        let length = (text as NSString).length
        let location = min(selection.location, length)
        textView.selectedRange = NSRange(location: location, length: min(selection.length, length - location))
        textView.typingAttributes = baseAttributes
        writing = false
        host.dictationDidWrite()
    }

    private func finish(as end: DictationEnd) {
        if let session {
            Task { await DictationDesk.shared.release(session) }
        }
        follower?.cancel()
        follower = nil
        session = nil
        press = DictationPress()
        snapshot = DictationSnapshot(ended: end, take: takes)
        localArm = nil
        sendsAtEnd = false
        ending = end
        endingToken += 1
        button.flash(end)
        stopFrames()
        host?.dictationSetListening(false)
        holdsWords = false
        if clean { showRibbon(false) }
        switch end {
        case .kept, .sent, .nothingHeard: Theme.Haptics.listenEnd()
        case .discarded: Theme.Haptics.tap()
        case .problem(let problem):
            if problem == .microphoneDenied { readiness = .unavailable(.microphoneDenied) }
            Theme.Haptics.warning()
        }
        UIAccessibility.post(notification: .announcement, argument: DictationReading.announce(end))
        MidgarLog.info("dictation: take \(takes) ended \(end)", category: .chat)
        redraw(animated: true)
        if let hint = DictationReading.ending(end) {
            let token = endingToken
            DispatchQueue.main.asyncAfter(deadline: .now() + hint.lingers) { [weak self] in
                guard let self, self.endingToken == token, self.session == nil else { return }
                self.ending = nil
                self.discarded = nil
                self.redraw(animated: true)
            }
        }
    }

    /// The person typed mid-take, left the chat or the app went away: the take stops where it
    /// stands and the box keeps exactly what it shows, in ink. A take whose words were waiting
    /// for its end lands them as it stands; a keystroke's landing waits for the keystroke, so the
    /// words go ahead of what was typed.
    func stopKeepingShown(afterKeystroke: Bool = false) {
        guard let session, !detached else { return }
        detached = true
        enqueue { _ = await session.finish() }
        if clean {
            let words = snapshot.words
            finish(as: .kept(words: snapshot.wordCount))
            if afterKeystroke {
                DispatchQueue.main.async { [weak self] in self?.landStopped(words) }
            } else {
                landStopped(words)
            }
            return
        }
        if let textView = host?.dictationTextView {
            let full = NSRange(location: 0, length: textView.textStorage.length)
            textView.textStorage.beginEditing()
            ChipSeats.ink(textView.textStorage, baseAttributes, in: full)
            textView.textStorage.endEditing()
            textView.typingAttributes = baseAttributes
        }
        finish(as: .kept(words: snapshot.wordCount))
    }

    /// A take stopped before its end, by a key pressed mid-take or the chat going away: its words
    /// land where it began, ahead of anything typed since, as one undo step, and the caret stays
    /// where the typing left it. A box changed ahead of that point takes them at the caret.
    private func landStopped(_ words: String) {
        guard !words.isEmpty, let host else { return }
        let textView = host.dictationTextView
        let current = textView.text ?? ""
        let caret = textView.selectedRange
        let composition: DictationComposition
        let target: NSRange
        if let landed = anchor.land(words, in: current) {
            composition = landed
            let grown = composition.text.utf16.count - current.utf16.count
            let shifted = caret.location >= anchor.before.utf16.count ? grown : 0
            target = NSRange(location: caret.location + shifted, length: caret.length)
        } else {
            let ns = current as NSString
            let start = min(caret.location, ns.length)
            composition = DictationInsertion(before: ns.substring(to: start), after: ns.substring(from: start))
                .compose(settled: words, heard: "")
            target = NSRange(location: composition.caretUTF16, length: 0)
        }
        write(composition.text, selection: target)
        registerUndo(on: textView, back: (current, caret), forward: (composition.text, target))
        textView.scrollRangeToVisible(textView.selectedRange)
        glow(composition.takeUTF16)
    }

    /// The words a take that waited for its end has just written arrive lit in the accent and dry
    /// into the box's ink, so the eye finds what came in without reading the whole box again.
    private func glow(_ range: NSRange) {
        guard let textView = host?.dictationTextView, range.length > 0,
            NSMaxRange(range) <= textView.textStorage.length
        else { return }
        let expected = textView.text ?? ""
        textView.textStorage.addAttribute(.foregroundColor, value: Theme.Color.accent, range: range)
        glowToken += 1
        let token = glowToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.glowToken == token, let host = self.host else { return }
            if self.isOpen, !self.clean { return }
            let textView = host.dictationTextView
            let dry = {
                if textView.text == expected {
                    textView.textStorage.addAttribute(.foregroundColor, value: Theme.Color.label, range: range)
                } else {
                    let whole = NSRange(location: 0, length: textView.textStorage.length)
                    textView.textStorage.addAttribute(.foregroundColor, value: Theme.Color.label, range: whole)
                }
            }
            if UIAccessibility.isReduceMotionEnabled {
                dry()
            } else {
                UIView.transition(
                    with: textView, duration: 0.5, options: [.transitionCrossDissolve, .allowUserInteraction],
                    animations: dry)
            }
            host.dictationDidWrite()
        }
    }

    /// Lays the ribbon over the box's words and trades places with them: the words fade out as the
    /// ribbon fades in, and back.
    private func showRibbon(_ shown: Bool) {
        guard let host else { return }
        let ribbon = installedRibbon(in: host)
        let textView = host.dictationTextView
        ribbon.isLeaving = !shown
        if shown {
            UIView.performWithoutAnimation { textView.superview?.layoutIfNeeded() }
            makeRoom()
        }
        ribbon.setShown(shown, animated: true)
        UIView.animate(withDuration: shown ? 0.16 : 0.26, delay: shown ? 0 : 0.08, options: [.beginFromCurrentState, .allowUserInteraction]) {
            textView.alpha = shown ? 0 : 1
        }
        showPlaceholder()
    }

    /// What the empty box says is there while neither the voice nor a line about the take is in its place.
    private func showPlaceholder() {
        guard let placeholder = host?.dictationPlaceholder else { return }
        let shown = !(clean && isOpen) && !statusSharesLine
        guard (placeholder.alpha > 0.5) != shown else { return }
        UIView.animate(withDuration: shown ? 0.26 : 0.16, delay: shown ? 0.08 : 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            placeholder.alpha = shown ? 1 : 0
        }
    }

    /// Keeps the voice clear of the words standing in the same line. In a box that is a page already, for what
    /// was written before the take, they stand under it and the voice has the whole width.
    private func makeRoom() {
        guard let ribbon = builtRibbon, let builtHint else { return }
        guard statusSharesLine, let box = host?.dictationBox else { return ribbon.makeRoom(0) }
        let isBackward = box.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let line = builtHint.convert(builtHint.bounds, to: box), across = ribbon.convert(ribbon.bounds, to: box)
        guard line.midY > across.minY, line.midY < across.maxY else { return ribbon.makeRoom(0) }
        let gap = isBackward ? across.maxX - line.maxX : line.minX - across.minX
        ribbon.makeRoom(max(0, gap + builtHint.reach + Theme.Spacing.xs))
    }

    /// How far past one line of words the voice may rise, which leaves it air in the box of one line.
    private static let ribbonOutset: CGFloat = 4

    private func installedRibbon(in host: any DictationComposerHost) -> DictationRibbon {
        if let builtRibbon { return builtRibbon }
        let ribbon = DictationRibbon()
        let textView = host.dictationTextView
        textView.superview?.insertSubview(ribbon, aboveSubview: textView)
        NSLayoutConstraint.activate([
            ribbon.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 2),
            ribbon.trailingAnchor.constraint(equalTo: textView.trailingAnchor, constant: -2),
            ribbon.topAnchor.constraint(equalTo: textView.topAnchor, constant: -Self.ribbonOutset),
            ribbon.bottomAnchor.constraint(equalTo: textView.bottomAnchor, constant: Self.ribbonOutset),
        ])
        builtRibbon = ribbon
        return ribbon
    }

    /// The ribbon brought up to the voice, or its bars let sink once the take stops listening. The light round
    /// the box and the key follows it at every other bar, in the same stroke, and the system eases it there.
    private func drawRibbon(at time: CFTimeInterval) {
        guard !hasSunk, let ribbon = builtRibbon, !ribbon.isHidden else { return }
        let face = self.face
        guard face != .settling else {
            hasSunk = true
            return ribbon.sink()
        }
        wave.feed(level: session?.level ?? 0, words: heardCount, at: time)
        guard ribbon.follow(wave, danger: face.tone == .danger) else { return }
        beat += 1
        if beat.isMultiple(of: 2) { light(over: 2 * DictationWave.pitch) }
    }

    private func light(over duration: TimeInterval) {
        button.setHalo(level, over: duration)
        edge.setLevel(level, over: duration)
    }

    static let pace = CAMediaTimingFunction(name: .linear)

    /// The person wrote in the box after a discard: Undo would write the old take over their words,
    /// so it is no longer offered.
    ///
    /// A line standing where they now write gives way at once, whatever it was about.
    private func boxEdited() {
        guard discarded != nil || ending == .discarded || statusSharesLine else { return }
        discarded = nil
        if ending == .discarded || statusSharesLine { ending = nil }
        if statusSharesLine { notice = nil }
        redraw(animated: true)
    }

    /// Words came into the box or went out of it: a line that stood in their place moves under them, or back.
    func boxDidChange() {
        guard !isOpen, builtHint?.hint != nil, coversWords == statusSharesLine else { return }
        redraw(animated: true)
    }

    private func undoDiscard() {
        guard let discarded else { return }
        let before = (host?.dictationTextView.text ?? "", host?.dictationTextView.selectedRange ?? NSRange())
        let after = (discarded.text, NSRange(location: discarded.caret, length: 0))
        write(after.0, selection: after.1)
        if let textView = host?.dictationTextView { registerUndo(on: textView, back: before, forward: after) }
        self.discarded = nil
        ending = nil
        Theme.Haptics.tap()
        redraw(animated: true)
    }

    /// Runs `work` after everything already asked of the take, so a quick tap's switch to
    /// hands-free never reaches the take before the take has opened.
    private func enqueue(_ work: @escaping @Sendable () async -> Void) {
        let previous = chain
        chain = Task {
            await previous?.value
            await work()
        }
    }

    private func redraw(animated: Bool) {
        let face = self.face
        button.isUndecided = isUndecided
        button.apply(face, animated: animated)
        edge.setLit(face.litEdge, danger: face.tone == .danger, animated: animated)
        let invite: DictationSendInvite
        switch face {
        case .listening(.held, .send): invite = .armed
        case .listening(.held, .none): invite = .invited
        default: invite = .none
        }
        if invite != lastInvite {
            lastInvite = invite
            host?.dictationInvite(invite)
        }
        drawHint(face)
    }

    /// What a take’s clock is read at. It runs as slowly as everything else while the app is filmed.
    private var takeTime: TimeInterval {
        let now = ProcessInfo.processInfo.systemUptime
        guard MidgarFilmPace.isSlowed, let began = snapshot.startedAt else { return now }
        return began + (now - began) / MidgarFilmPace.factor
    }

    private func drawHint(_ face: DictationFace) {
        var shown = seen
        if !face.showsBars, let ending { shown.ended = ending }
        let reading = DictationReading.hint(
            face: face, snapshot: shown, now: takeTime, surface: .touch, chord: nil)
        let live = face.showsBars || face.isPreparing || ending != nil ? reading : nil
        let hint = live ?? notice
        lastSecond = DictationReading.secondsOpen(snapshot, takeTime)
        guard hint != nil || builtHint != nil else { return }
        statusSharesLine = hint != nil && !coversWords
        self.hint.show(hint, undoAvailable: discarded != nil, terse: statusSharesLine && (isUndecided || isLearnt(hint)))
        host?.dictationShowStatus(self.hint, shown: hint != nil, sharesLine: statusSharesLine)
        showPlaceholder()
        makeRoom()
    }

    /// Whether a line in the words' own place would stand on something written: the words of a take shown as
    /// they are heard, or what the box holds once no voice is drawn over it.
    private var coversWords: Bool {
        if isOpen { return !clean }
        return !(host?.dictationTextView.text ?? "").isEmpty
    }

    /// Whether how the take ends has stood long enough to be known, so its room can go to the voice. A lesson
    /// begins again when it changes, as a hold engaging changes it, and stays while a held finger slides.
    private func isLearnt(_ hint: DictationHint?) -> Bool {
        guard let hint, hint.isLesson else {
            lesson = nil
            return false
        }
        let now = CACurrentMediaTime()
        if lesson?.text != hint.text { lesson = (hint.text, now) }
        return !isSliding && now - (lesson?.since ?? now) >= DictationHint.readFor
    }

    /// A line that is about dictation rather than about a take — a speech model that did not
    /// arrive — shown in the box for as long as a warning lingers.
    private func say(_ line: DictationHint) {
        notice = line
        noticeToken += 1
        let token = noticeToken
        redraw(animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + line.lingers) { [weak self] in
            guard let self, self.noticeToken == token else { return }
            self.notice = nil
            self.redraw(animated: true)
        }
    }

    /// The voice is read twice for every bar of the ribbon, which the system slides and stretches between
    /// readings at the display's own rate. Beside words written as they are heard the microphone's five bars
    /// are drawn from here, frame by frame.
    private func startFrames() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: FrameTarget(self), selector: #selector(FrameTarget.tick(_:)))
        link.preferredFrameRateRange = (clean ? MidgarFrameRate.ambient : .drift).range()
        link.add(to: .main, forMode: .common)
        displayLink = link
        lastFrame = CACurrentMediaTime()
    }

    private func stopFrames() {
        displayLink?.invalidate()
        displayLink = nil
    }

    fileprivate func frame(at time: CFTimeInterval) {
        let dt = time - lastFrame
        lastFrame = time
        let target = session?.level ?? 0
        level = VoiceCallLevels.smoothed(previous: level, target: target, dt: dt)
        if clean {
            drawRibbon(at: time)
        } else {
            let isStill = face == .settling
            button.setLevels(
                isStill
                    ? [Double](repeating: DictationBars.floor, count: DictationBars.count)
                    : DictationBars.heights(
                        level: level, time: time, reduceMotion: UIAccessibility.isReduceMotionEnabled))
            light(over: 0)
        }
        let second = DictationReading.secondsOpen(snapshot, takeTime)
        if second != lastSecond || lessonIsOver(at: time) { drawHint(face) }
    }

    private func lessonIsOver(at time: CFTimeInterval) -> Bool {
        guard statusSharesLine, !isSliding, !isUndecided, let since = lesson?.since else { return false }
        return time - since >= DictationHint.readFor && !hint.isTerse
    }

    #if DEBUG
        /// Stages one state in the demo world for a screenshot: `TAILSCODE_DICTATION=hands`, `land`
        /// (a take stopped after four seconds), `held`, `cancel`, `send`, `discarded`, `preparing` or
        /// `blocked`.
        func stageIfAsked() {
            guard !staged, engines.demo, let stage = ProcessInfo.processInfo.environment["TAILSCODE_DICTATION"] else {
                return
            }
            staged = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.stage(stage) }
        }

        /// Opens a hands-free take for `seconds` and lets its words land in the box, for `FilmScenes`.
        func film(for seconds: Double) {
            open(mode: .handsFree)
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.stop(sending: false) }
        }

        private func stage(_ stage: String) {
            switch stage {
            case "preparing":
                readiness = .downloading(0.34)
                redraw(animated: true)
            case "blocked":
                readiness = .unavailable(.microphoneDenied)
                redraw(animated: true)
                presentBlocked(.microphoneDenied)
            case "hands":
                open(mode: .handsFree)
            case "land":
                open(mode: .handsFree)
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { [weak self] in self?.stop(sending: false) }
            default:
                act(press.down(at: CACurrentMediaTime(), listening: false))
                let arm: DictationArm? = stage == "cancel" ? .cancel : (stage == "send" ? .send : nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
                    guard let self, self.session != nil else { return }
                    if stage == "discarded" {
                        self.cancel()
                    } else if let arm {
                        self.setArm(arm)
                    }
                }
            }
        }
    #endif

    private final class FrameTarget: NSObject {
        weak var owner: DictationController?
        init(_ owner: DictationController) { self.owner = owner }
        @MainActor @objc func tick(_ link: CADisplayLink) {
            guard let owner else {
                link.invalidate()
                return
            }
            owner.frame(at: link.timestamp)
        }
    }
}
