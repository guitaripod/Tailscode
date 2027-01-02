import GameController
import MidgarCore
import TailscodeCore
import UIKit

/// Levels on a keyboard, which answer a pick with the box the keyboard writes in.
@MainActor
protocol PowerKeys: AnyObject {
    /// Answers a level that was picked, on the keyboard or anywhere else, and says where on the screen the key it was pressed on is, for one pressed here.
    func answer() -> CGPoint?
    /// Lands the level in force with its whole blow, as a pick from `old`.
    func land(from old: PowerTier)
    /// Takes the blow of a message going out, `delay` seconds from now.
    func flare(after delay: Double)
}

/// A message box's keyboard with its levels on it. Whoever owns the box says what the model takes
/// and what is in force (`show`, or the pill beside it, `ModelDialPill.keys`), the box's aura when a level was picked and how hard it
/// landed (`ComposerAura.keyboard`), and whoever owns the box who the message goes to; this keeps the
/// row on the keyboard told of all three. The row is made the first time the box is written in.
@MainActor
final class PowerKeyboard: PowerKeys {
    private weak var box: UITextView?
    private var row: PowerDeckRow?
    private let empty = UIView()
    private var options: [String] = []
    private var effort: String?
    private var watch: PowerWatch?
    /// The turns of the phone so far, and whether one is on.
    private var turns = 0, isTurning = false

    /// Asks for a level picked on the keyboard, as soon as a finger rests on it, or for the server's choice where
    /// that is what a finger took back.
    var onPick: ((String?) -> Void)?
    /// Says that the hand is off the row, and the level it found there.
    var onRest: ((String?) -> Void)?
    /// Who the next message goes to, and the conversation that keeps its motion its own.
    var agent: (() -> (crest: AgentCrest, seed: String)?)?
    /// Whether a row of levels stands on the keyboard of the box, or is on its way there. What says the level
    /// elsewhere has no need to while it does.
    private(set) var stands = false
    /// Says that `stands` has changed, as the keyboard sets out.
    var onStand: (() -> Void)?
    var isEnabled = true {
        didSet { row?.deck.isEnabled = isEnabled }
    }

    /// Whether the words in the box ask for the power, which the message then goes out at whatever the
    /// level says.
    var isSummoned = false {
        didSet {
            guard isSummoned != oldValue else { return }
            refresh()
        }
    }

    init(of box: UITextView) {
        self.box = box
        watch = PowerWatch(icons: true) { [weak self] in self?.refresh() }
        box.registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { [weak self] (box: UITextView, _) in
            self?.row?.dress(like: box)
        }
        box.registerForTraitChanges([UITraitVerticalSizeClass.self]) { [weak self] (_: UITextView, _) in self?.turn() }
        let center = NotificationCenter.default
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillChangeFrameNotification] {
            center.addObserver(self, selector: #selector(keyboardMoves), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(keyboardLeaves), name: UIResponder.keyboardWillHideNotification, object: nil)
        center.addObserver(self, selector: #selector(ride), name: KeyboardPlace.turns, object: nil)
        center.addObserver(self, selector: #selector(fit), name: KeyboardPlace.resizes, object: nil)
        center.addObserver(self, selector: #selector(stray), name: KeyboardPlace.strays, object: nil)
        for name in [Notification.Name.GCKeyboardDidConnect, .GCKeyboardDidDisconnect] {
            center.addObserver(self, selector: #selector(hardwareMoves), name: name, object: nil)
        }
    }

    /// Fits the row to where the keyboard is going, and puts it on or takes it off where that changed
    /// whether one stands there, once the keyboard has said where it stands: a row that leaves while the
    /// device is still turning has its height counted for good.
    @objc private func keyboardMoves(_ note: Notification) {
        row?.hidePicture()
        var isLeaving = false
        defer { tell(isLeaving: isLeaving) }
        if let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect, let screen = box?.window?.windowScene?.screen.bounds {
            isLeaving = KeyboardPlace.isLeaving(end, on: screen)
            row?.letGo(isLeaving: isLeaving, isWriting: box?.isFirstResponder == true)
        }
        guard let box, box.isFirstResponder else { return }
        KeyboardWarmth.isLoaded = true
        row?.rise(by: KeyboardPlace.slip(note, in: box.window))
        let worn = box.inputAccessoryView === row ? row : nil, isWorn = worn?.isOut == true
        let height = CGFloat(KeyboardFinish.of(box.traitCollection).build.height)
        guard let below = KeyboardPlace.read(note, for: box, height: height, reach: worn?.reach ?? 0) else { return }
        let isOffered = KeyboardPlace.isOffered(to: box)
        if isOffered {
            row?.meet(KeyboardPlace.ends(under: box.window))
            row?.stand(over: below)
        }
        guard isOffered != isWorn else { return }
        Task { [weak self] in self?.refresh() }
    }

    @objc private func keyboardLeaves() { tell(isLeaving: true) }

    /// Reads whether the row stands now, and says so where that is news.
    private func tell(isLeaving: Bool = false) {
        let isUp = box.map { box in
            !isLeaving && box.isFirstResponder && box.inputAccessoryView === row && row?.isOut == true
                && KeyboardPlace.isOffered(to: box)
        } ?? false
        guard isUp != stands else { return }
        stands = isUp
        onStand?()
    }

    @objc private func hardwareMoves(_ note: Notification) {
        KeyboardPlace.noteHardware(connected: note.name == .GCKeyboardDidConnect)
    }

    /// The levels the model takes and the one in force.
    func show(options: [String], effort: String?) {
        self.options = options
        self.effort = effort
        refresh()
    }

    /// Has the row on the keyboard before it comes up.
    func ready() {
        guard let box else { return }
        guard Power.current.isOn(.keys), KeyboardPlace.isOffered(to: box),
            let deck = PowerDeck.read(options: options, effort: effort, summoned: isSummoned)
        else { return wear(false) }
        let began = CACurrentMediaTime(), isNew = row == nil
        let row = row ?? PowerDeckRow()
        if isNew {
            self.row = row
            row.deck.isEnabled = isEnabled
            row.deck.onPick = { [weak self] level in self?.onPick?(level) }
            row.deck.onRest = { [weak self] level in self?.onRest?(level) }
        }
        row.dress(like: box)
        row.meet(KeyboardPlace.ends(under: box.window))
        let who = agent?()
        row.deck.show(PowerDeckView.Content(deck: deck, crest: who?.crest, seed: who?.seed ?? "keyboard", effort: effort))
        wear(true)
        guard isNew else { return }
        let took = (CACurrentMediaTime() - began) * 1000
        MidgarLog.info("Keyboard levels: \(deck.keys.count) keys made in \(took.formatted(.number.precision(.fractionLength(1)))) ms", category: .performance)
    }

    /// Reads everything again for a row somebody could be looking at. One that is going down with its keyboard
    /// is left as it is: the box asks again before the next one comes up.
    private func refresh() {
        guard !isTurning, let box, box.isFirstResponder || row.map({ $0.window == nil }) == true else { return }
        ready()
    }

    /// Has the row on the keyboard, or off it. One that is down is handed its row before it comes up. One that
    /// is up brings a row it is handed out from behind its keys by itself, and drops one it has to give back
    /// between two frames, so that one goes back behind the keys first. Where the keyboard itself is on its way
    /// to a place that has no room for a row it is dropped all the same. A keyboard still on the glass when the box
    /// is written in again, as after a way back that was broken off, has its row yet and keeps it.
    private func wear(_ isOut: Bool) {
        defer { if !isOut { tell() } }
        guard let box, let row, let screen = box.window?.windowScene?.screen.bounds else { return }
        let isUp = box.isFirstResponder, isWorn = box.inputAccessoryView === row
        if isUp, isWorn, row.window != nil, KeyboardPlace.isOffered(to: box) {
            guard row.isOut != isOut else { return }
            KeyboardPlace.glide(row, out: isOut, on: screen) { [weak self] in
                if !row.isOut { self?.giveBack() }
            }
        } else if !isOut {
            giveBack()
        } else if !isUp || !isWorn {
            if isUp { KeyboardTopGuide.hold() } else { KeyboardTopGuide.ready() }
            guard !isWorn || !row.isOut || row.window == nil else { return row.appear() }
            row.stand(across: min(screen.width, box.window?.bounds.width ?? screen.width), isUp: isUp)
            hand(row)
        }
    }

    /// Takes the row off the keyboard, which is handed an empty view for it on a phone on its side: one that is
    /// handed nothing there goes on counting the row in the place it announces.
    private func giveBack() {
        guard let box, let row, box.inputAccessoryView === row else { return }
        hand(box.isFirstResponder && box.traitCollection.verticalSizeClass == .compact ? empty : nil)
    }

    private func hand(_ accessory: UIView?) {
        guard let box else { return }
        box.inputAccessoryView = accessory
        if box.isFirstResponder { box.reloadInputViews() }
    }

    /// Keeps the row out of a turn of the phone. The keyboard carries only what it draws itself through one, and
    /// goes on counting a row that is taken off it at any time but the end, so one that has no place on a phone
    /// on its side vanishes at the start and is given back the moment the turn is over. One that has comes once
    /// the keyboard has come to rest, and has let go of the empty view it was handed: it brings a row out from
    /// behind its keys only where nothing stood.
    private func turn() {
        guard let box, let turn = box.window?.rootViewController?.transitionCoordinator else { return }
        turns += 1
        isTurning = true
        tell()
        let row = box.traitCollection.verticalSizeClass == .compact && row?.window != nil ? row : nil
        row?.vanish()
        turn.animate(alongsideTransition: nil) { [weak self, turns] _ in
            guard let self else { return }
            guard row == nil else { return self.stand(after: turns) }
            if box.inputAccessoryView === self.empty { self.hand(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.stand(after: turns) }
        }
    }

    /// Leaves the row on the keyboard for a turn of a device that has room for it either way up: the system turns
    /// it with the keys, as long as nobody takes what the keyboard announces on the way for where it stands.
    @objc private func ride(_ note: Notification) {
        guard let turn = note.object as? KeyboardPlace.Turn, box?.window != nil else { return }
        turns += 1
        isTurning = true
        turn.coordinator.animate(alongsideTransition: nil) { [weak self, turns] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self?.stand(after: turns) }
        }
    }

    /// Fits the ends of the row to a window that has another size or another place on the screen, and puts the row on
    /// a keyboard that is up, or takes it off, where that changed whether it has a place.
    @objc private func fit() {
        guard let box, box.isFirstResponder else { return }
        if !KeyboardPlace.isBeingSized(box.window) { row?.rise(by: 0) }
        row?.meet(KeyboardPlace.ends(under: box.window))
        guard KeyboardPlace.isOffered(to: box) != (box.inputAccessoryView === row && row?.isOut == true)
        else { return }
        refresh()
    }

    /// Has the row out of sight while a keyboard that has turned before the device has leaves it loose over the
    /// keys, until the turn that follows is over.
    @objc private func stray() {
        guard !isTurning, box?.window != nil else { return }
        turns += 1
        isTurning = true
        row?.vanish()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, turns] in self?.stand(after: turns) }
    }

    /// Ends the turn it is told of, unless the device has set out on another.
    private func stand(after turn: Int) {
        guard turn == turns else { return }
        isTurning = false
        refresh()
        row?.appear()
        tell()
    }

    func answer() -> CGPoint? {
        guard let deck = row?.deck, deck.window != nil else { return nil }
        return deck.answer()
    }

    func land(from old: PowerTier) { row?.deck.land(from: old) }

    func flare(after delay: Double) { row?.deck.flare(after: delay) }

    #if DEBUG
        /// The row on the keyboard now, for a scripted walk that has no finger.
        var staged: PowerDeckView? { row?.deck }
    #endif
}
