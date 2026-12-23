import AppKit
import TailscodeCore

/// What the layer has to be told, because no view knows it: where the keyboard is, and so which key does
/// what from there.
@MainActor
protocol KeyGuide: AnyObject {
    var shortcuts: ShortcutSet { get }
    var guidedWindow: NSWindow? { get }
    /// Whether something in the guided window lies over the chats and has its keys to itself.
    var isCovered: Bool { get }
    /// What a view's cap reads from where the keyboard is now. Nothing when no key does it from there.
    func cap(on view: NSView, for tag: KeyTag) -> String?
    /// The key a view's hover help teaches, whichever way the keyboard is being used now.
    func keyInHelp(on view: NSView, for tag: KeyTag) -> String?
    /// Views that stand for a shortcut by where they are now, such as the third chat in the list.
    func numbered(in window: NSWindow) -> [(view: NSView, frame: NSRect, tag: KeyTag)]
    /// Names the keys of what the system puts in a window by itself, such as the buttons it makes out of
    /// a toolbar's items, or presses by itself, such as those of a dialog. When it is too soon after the
    /// last time to do so again, how long that still takes.
    @discardableResult
    func dresses(_ window: NSWindow) -> TimeInterval?
    /// Things a pointer reaches by resting on them, which no view in the window stands for.
    func extras(in window: NSWindow) -> [KeyTarget]
    /// The keyboard went from one view of the guided window to another.
    func keyboardMoved()
    /// A key is about to press something there, which a hand on the mouse would have been seen doing.
    func pressLands(at point: NSPoint, in window: NSWindow)
}

/// Keys shown where they act: letters over everything a pointer could press while a hand asks for them,
/// and, when the person wants them there, every control wearing the key it answers to. One layer serves
/// every window, sheet and popover. It draws over what is there, so nothing moves to make room.
@MainActor
final class KeyLayer {
    static let shared = KeyLayer()

    /// One thing that has been given letters.
    private struct Mark {
        var target: KeyTarget
        /// What it was when it was given them.
        let bearer: KeyHints.Bearer
        /// Where its letters go, from the view's own corner, so they stay on it when it moves.
        let offset: NSPoint
        let size: KeyCapLayout.Size
    }

    private struct Round {
        var hints: KeyHints
        var marks: [Mark]
        var revealed: [KeyRevealing]
        let monitor: EventLine.Reader
        weak var window: NSWindow?
        /// When what is gone was last looked for.
        var sought: TimeInterval = 0
        /// Which time letters went up this is.
        let number: Int
    }

    /// One key a view wears, and where its view was when it was set down.
    struct Worn: Equatable {
        let id: String
        let cap: String
        let frame: SplitRect
        let style: KeyCapLayout.Style
    }

    /// The caps of one window as they were last set down, kept while the same views stand in the same
    /// places, but only for a second: the words around a control change without it moving.
    private struct Laid {
        let worn: [Worn]
        let spots: [SplitRect?]
        let at: TimeInterval
    }

    weak var guide: KeyGuide?
    private var round: Round?
    private var rounds = 0
    private(set) var showsCaps = KeyLayer.prefersCaps
    private var laid: [ObjectIdentifier: Laid] = [:]
    private var dressed = NSHashTable<NSWindow>.weakObjects()
    private var lastLook: TimeInterval = 0
    private var lookIsDue = false
    private var dressIsDue = false
    private var lateLooks: [DispatchWorkItem] = []
    private var isScrolling = false
    private var observer: CFRunLoopObserver?
    private var monitor: Any?
    private var lastAsked: Any?
    private var keyboardWatch: NSKeyValueObservation?
    /// Whether the last thing the person used was the keyboard, so what it opens is worked by it too.
    var handIsOnKeys = false
    /// When a key last pressed something.
    var pressedAt: TimeInterval = -.infinity
    /// The first key of a sequence pressed in a window that has no keys of its own.
    var held: [KeyChord] = []
    /// Where the keyboard is in a window or a popover whose controls the system gives none.
    var walk: KeyWalk?
    /// What keeps the ring around that where it belongs.
    var ringWatch: CFRunLoopObserver?
    /// The field Escape last took the keyboard off, which the key that starts writing gives it back to.
    weak var left: NSView?
    let popovers = NSHashTable<NSPopover>.weakObjects()
    /// The windows that hold words nobody has saved, each with whether it does now.
    let guarded = NSMapTable<NSWindow, KeyGuard>.weakToStrongObjects()
    /// Popovers a key opened, which get the keyboard the moment they are up.
    let askedFor = NSHashTable<NSPopover>.weakObjects()
    /// Where the keyboard was before each of them came up.
    let cameFrom = NSMapTable<NSPopover, KeyReturn>.weakToStrongObjects()
    /// A check presses things itself, in the same turn.
    var pressesAtOnce = false
    /// What a key is holding down, and which key that is.
    private weak var gripped: (any KeyHeld)?
    private var gripKey: UInt16?

    static let capsKey = "tailscode.showsKeys"
    /// Posted when caps on controls went on or off, for a switch elsewhere that shows which.
    static let capsMoved = Notification.Name("tailscode.showsKeys.moved")
    static var prefersCaps: Bool { UserDefaults.standard.bool(forKey: capsKey) }

    var isHinting: Bool { round != nil }

    /// Starts listening, ahead of the window's own keys and of any sheet's.
    func install(guide: KeyGuide) {
        self.guide = guide
        guard monitor == nil else { return }
        monitor = EventLine.add([.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown], ahead: true) { [weak self] event in
            self?.sees(event) == true ? nil : event
        }
        lastAsked = EventLine.add(.keyDown) { [weak self] event in self?.closes(event) == true ? nil : event }
        NSEvent.addLocalMonitorForEvents(matching: .keyUp) { event in
            MainThread.call { KeyLayer.shared.released(event.keyCode) }
            return event
        }
        watchWindows()
        keyboardWatch = guide.guidedWindow?.observe(\.firstResponder) { _, _ in
            MainThread.call { KeyLayer.shared.guide?.keyboardMoved() }
        }
        showCaps(showsCaps, remembers: false)
    }

    /// Puts letters on everything that can be pressed in the window, or in the sheet or popover that is
    /// open over it. One that holds nothing to press leaves them to the window. Whether there was
    /// anything to put them on.
    @discardableResult
    func begin(in asked: NSWindow) -> Bool {
        leave()
        let over = surface(over: asked)
        guard letters(on: over) || over !== asked && over.sheetParent == nil && letters(on: asked) else { return false }
        let number = rounds
        later(KeyHints.secondLook) { [weak self] in self?.lookOver(number) }
        return true
    }

    /// Gives letters to what was not there yet when they went up, which gives everything new ones: not once
    /// one has been typed, and never a second time, when they are being read.
    private func lookOver(_ number: Int) {
        guard round?.number == number, round?.hints.typed.isEmpty == true, let window = round?.window else { return }
        seek(now: true)
        let known = Set((round?.marks ?? []).compactMap { $0.target.view }.map(ObjectIdentifier.init))
        let found = KeyFinder.look(at: window, reveal: round?.revealed.isEmpty == false).targets + (guide?.extras(in: window) ?? [])
        guard found.contains(where: { $0.view.map { !known.contains(ObjectIdentifier($0)) } == true }) else { return }
        leave()
        _ = letters(on: window)
    }

    private func letters(on window: NSWindow) -> Bool {
        guide?.dresses(window)
        KeyFinder.root(of: window)?.layoutSubtreeIfNeeded()
        let look = KeyFinder.look(at: window, reveal: true)
        let found = look.targets + (guide?.extras(in: window) ?? [])
        guard !found.isEmpty, let overlay = KeyOverlay.over(window) else {
            look.revealed.forEach { $0.revealForKeys(false) }
            return false
        }
        let turns = found.map(\.turn)
        let targets = KeyHints.order(found.map { overlay.place($0.frame) }, turns: turns).map { found[$0] }
        let hints = KeyHints(written: targets.map(\.letter))
        let caps = zip(hints.labels, targets).map { label, target in
            KeyCapLayout.Cap(KeyCapFace.size(of: label, isHint: true), on: overlay.place(target.frame), style: .hint)
        }
        let spots = KeyCapLayout.place(caps, in: overlay.room)
        let marks = zip(targets, zip(caps, spots)).map { target, place in
            let corner = target.view.map { overlay.place($0.convert($0.bounds, to: nil)) }
            return Mark(
                target: target, bearer: target.bearer,
                offset: NSPoint(x: place.1.x - (corner?.x ?? 0), y: place.1.y - (corner?.y ?? 0)), size: place.0.size)
        }
        let monitor = EventLine.add([.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown], ahead: true) { [weak self] event in
            self?.hears(event) == true ? nil : event
        }
        rounds += 1
        round = Round(hints: hints, marks: marks, revealed: look.revealed, monitor: monitor, window: window, number: rounds)
        watch()
        showRound()
        return true
    }

    /// Takes the letters away. Whether there were any.
    @discardableResult
    func leave() -> Bool {
        guard let gone = round else { return false }
        round = nil
        EventLine.remove(gone.monitor)
        gone.revealed.forEach { $0.revealForKeys(false) }
        if let window = gone.window { KeyOverlay.known(over: window)?.show([]) }
        laid = [:]
        watch()
        look(now: true)
        return true
    }

    private func hears(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else {
            leave()
            return false
        }
        if event.isARepeat { return true }
        guard let chord = MacKeys.chord(for: event) else {
            leave()
            return false
        }
        handIsOnKeys = true
        return take(chord, by: event.keyCode)
    }

    /// A key while letters are up, which are the only thing it can be about: whether it was taken. One
    /// that is not theirs takes them away and is spent on that, unless it was held with Control or
    /// Option, which goes on to mean what it always does. `key` is the one on the keyboard, for a press
    /// that lasts as long as it is down.
    func take(_ chord: KeyChord, by key: UInt16? = nil) -> Bool {
        guard var current = round else { return false }
        let answer = current.hints.press(chord)
        round = current
        switch answer {
        case .narrowed, .ignored: showRound()
        case .left:
            leave()
            return !chord.control && !chord.alt
        case .chosen(let index, let menu):
            seek(now: true)
            let target = round.flatMap { stands($0.marks[index], in: $0.window) ? $0.marks[index].target : nil }
            leave()
            if let target, menu || !holds(target, by: key) { press(target, menu: menu) }
        }
        return true
    }

    /// Whether the view still stands for what it did when it was given its letters.
    private func stands(_ mark: Mark, in window: NSWindow?) -> Bool {
        guard let view = mark.target.view, view.window === window, window != nil else { return false }
        return mark.bearer.home == nil || mark.bearer.home == mark.target.home
    }

    /// Gives the letters of what has been drawn anew since they were put up to what stands for it now. What
    /// is nowhere to be found is looked for again a few times a second, for a list can take a moment to
    /// put its rows back.
    private func seek(now: Bool = false) {
        guard var current = round, let window = current.window else { return }
        let gone = current.marks.indices.filter { !stands(current.marks[$0], in: window) }
        let time = ProcessInfo.processInfo.systemUptime
        guard !gone.isEmpty, now || time - current.sought > 0.15 else { return }
        current.sought = time
        if now { KeyFinder.root(of: window)?.layoutSubtreeIfNeeded() }
        let kept = Set(current.marks.indices).subtracting(gone).compactMap { current.marks[$0].target.view }
        let known = Set(kept.map(ObjectIdentifier.init))
        let look = KeyFinder.look(at: window, reveal: !current.revealed.isEmpty)
        let found = (look.targets + (guide?.extras(in: window) ?? [])).filter { target in
            target.view.map { !known.contains(ObjectIdentifier($0)) } == true
        }
        let places = KeyHints.find(gone.map { current.marks[$0].bearer }, among: found.map(\.bearer))
        for (index, place) in zip(gone, places) { if let place { current.marks[index].target = found[place] } }
        let shown = Set(current.revealed.map { ObjectIdentifier($0) })
        current.revealed += look.revealed.filter { !shown.contains(ObjectIdentifier($0)) }
        round = current
    }

    /// Takes hold of something that counts only once it has been held. Whether it is one of those.
    private func holds(_ target: KeyTarget, by key: UInt16?) -> Bool {
        guard let key, let view = target.view as? any KeyHeld, view.countsOnceHeld else { return false }
        grip(view, by: key)
        view.keyTakesHold()
        return true
    }

    /// Has the key that is down hold something until it is let go of, or until another key or a press
    /// says something else.
    func grip(_ view: any KeyHeld, by key: UInt16) {
        gripped = view
        gripKey = key
    }

    /// A key or a press while a key is holding something: the one that holds it says nothing more until
    /// it is let go, and anything else lets go first and then means what it always does.
    func grips(_ event: NSEvent) -> Bool {
        guard let gripKey else { return false }
        if event.type == .keyDown, event.keyCode == gripKey { return true }
        letGo()
        return false
    }

    func released(_ key: UInt16) {
        if key == gripKey { letGo() }
    }

    func letGo() {
        let held = gripped
        gripped = nil
        gripKey = nil
        held?.keyLetsGo()
    }

    /// The key of one of the app's shortcuts as it is written, for words that have to name it.
    func keyWords(for id: String) -> String? {
        (guide?.shortcuts ?? ShortcutSet.load()).spelled(id, on: .here)
    }

    /// Presses something for a hand on the keys. It waits until the key that chose it has been dealt
    /// with, since a menu it opens runs until it closes.
    func press(_ target: KeyTarget, menu: Bool) {
        guard let view = target.view, let window = view.window else { return }
        pressedAt = ProcessInfo.processInfo.systemUptime
        guide?.pressLands(at: view.convert(target.spot, to: nil), in: window)
        guard !pressesAtOnce else { return target.press(menu: menu) }
        RunLoop.main.perform(inModes: [.common]) { MainThread.call { target.press(menu: menu) } }
    }

    private func showRound() {
        seek()
        guard let round, let window = round.window, let overlay = KeyOverlay.over(window) else { return }
        let faces = round.marks.enumerated().compactMap { index, mark -> KeyOverlay.Face? in
            guard round.hints.remains(index), stands(mark, in: window), let view = mark.target.view else { return nil }
            let corner = overlay.place(view.convert(view.bounds, to: nil))
            return KeyOverlay.Face(
                frame: SplitRect(
                    x: corner.x + mark.offset.x, y: corner.y + mark.offset.y, width: mark.size.width,
                    height: mark.size.height), text: round.hints.labels[index], typed: round.hints.typed.count,
                isHint: true)
        }
        overlay.show(faces)
    }

    /// The letters each thing in sight has, and what the thing is, for a check.
    var readout: [(label: String, words: String, target: KeyTarget)] {
        guard let round else { return [] }
        return zip(round.hints.labels, round.marks).map { ($0, $1.target.words, $1.target) }
    }

    func showCaps(_ on: Bool, remembers: Bool = true) {
        if remembers { UserDefaults.standard.set(on, forKey: Self.capsKey) }
        showsCaps = on
        laid = [:]
        watch()
        look(now: true)
        if remembers { NotificationCenter.default.post(name: Self.capsMoved, object: nil) }
    }

    /// Reads again what every control wears, after something the caps depend on has changed.
    func refresh() {
        guard showsCaps else { return }
        laid = [:]
        look(now: true)
    }

    /// Follows the views for as long as something of the layer's stands on them, and no longer.
    private func watch() {
        let isNeeded = showsCaps || round != nil
        if isNeeded, observer == nil { observer = makeObserver() }
        guard !isNeeded, let observer else { return }
        CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        self.observer = nil
    }

    /// What the layer draws is looked at whenever the app has done something, right before it goes to
    /// sleep: a view that moved, came or went did so in that time.
    private func makeObserver() -> CFRunLoopObserver? {
        let made = CFRunLoopObserverCreateWithHandler(
            kCFAllocatorDefault, CFRunLoopActivity.beforeWaiting.rawValue, true, 0
        ) { _, _ in
            MainThread.call { KeyLayer.shared.look() }
        }
        if let made { CFRunLoopAddObserver(CFRunLoopGetMain(), made, .commonModes) }
        return made
    }

    /// Sets every window's caps down where their views are, at most once a frame.
    func look(now: Bool = false) {
        if round != nil { return showRound() }
        guard showsCaps || dressed.count > 0 else { return }
        let time = ProcessInfo.processInfo.systemUptime
        guard now || time - lastLook >= Self.pace else {
            guard !lookIsDue else { return }
            lookIsDue = true
            return later(Self.pace) { [weak self] in self?.lookIsDue = false }
        }
        lastLook = time
        var moved = false
        if showsCaps { dressAll() }
        let views = Dictionary(grouping: showsCaps ? KeyManners.tagged.allObjects : []) { view in
            view.window.map(ObjectIdentifier.init)
        }
        for window in NSApp.windows where window.isVisible {
            let worn = showsCaps ? worn(in: window, among: views[ObjectIdentifier(window)] ?? []) : []
            if worn.isEmpty, !dressed.contains(window) { continue }
            guard let overlay = worn.isEmpty ? KeyOverlay.known(over: window) : KeyOverlay.over(window) else { continue }
            if worn.isEmpty { dressed.remove(window) } else { dressed.add(window) }
            moved = dress(window, overlay, in: worn, at: time) || moved
        }
        if moved { lookAgain() }
    }

    /// Has every window say what its controls answer to, and comes back for one it was too soon for, once,
    /// however many looks fall into that time.
    private func dressAll() {
        let waits = NSApp.windows.filter(\.isVisible).compactMap { guide?.dresses($0) }
        guard let wait = waits.max(), !dressIsDue else { return }
        dressIsDue = true
        later(wait) { [weak self] in
            self?.dressIsDue = false
            self?.look(now: true)
        }
    }

    /// How often the caps follow what moves under them.
    private static let pace = 1.0 / 60

    private func later(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainThread.call { work() } }
    }

    /// Two more looks once things have come to rest: a view can be laid out after the app says it is
    /// done, and the words beside one can change without it moving.
    private func lookAgain() {
        lateLooks.forEach { $0.cancel() }
        lateLooks = [0.12, 1.05].map { delay in
            let look = DispatchWorkItem { MainThread.call { KeyLayer.shared.look(now: true) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: look)
            return look
        }
    }

    private func dress(_ window: NSWindow, _ overlay: KeyOverlay, in worn: [Worn], at time: TimeInterval) -> Bool {
        let key = ObjectIdentifier(window)
        if let known = laid[key], known.worn == worn, time - known.at < 1 { return false }
        let moved = laid[key]?.worn != worn
        let caps = worn.map { KeyCapLayout.Cap(KeyCapFace.size(of: $0.cap, isHint: false), on: $0.frame, style: $0.style) }
        let spots = KeyCapLayout.placeClear(
            caps, in: overlay.room, around: KeyInk.near(worn.map(\.frame), in: window, on: overlay))
        laid[key] = Laid(worn: worn, spots: spots, at: time)
        overlay.show(
            zip(worn, spots).compactMap { worn, spot in
                spot.map { KeyOverlay.Face(frame: $0, text: worn.cap, isHint: false) }
            })
        return moved
    }

    /// Everything that shows a key in this window now, and the key, in reading order.
    func worn(in window: NSWindow, among tagged: [NSView]? = nil) -> [Worn] {
        guard let guide, hasTheKeyboard(window), let overlay = KeyOverlay.over(window) else { return [] }
        let views = tagged ?? KeyManners.tagged.allObjects.filter { $0.window === window }
        let own = views.flatMap { view in
            Self.parts(of: view).compactMap { seen, tag in
                guide.cap(on: view, for: tag).map {
                    Worn(id: tag.name, cap: $0, frame: overlay.place(view.convert(seen, to: nil)), style: .key)
                }
            }
        }
        let counted = isScrolling ? [] : guide.numbered(in: window).compactMap { view, frame, tag in
            guide.cap(on: view, for: tag).map {
                Worn(id: tag.name, cap: $0, frame: overlay.place(frame), style: .number)
            }
        }
        return own.sorted { ($0.frame.y, $0.frame.x) < ($1.frame.y, $1.frame.x) } + counted
    }

    /// What shows of a view under each key it wears: all of it, or one of the choices it offers.
    private static func parts(of view: NSView) -> [(seen: NSRect, tag: KeyTag)] {
        guard let manners = view.keyManners, let seen = inSight(view) else { return [] }
        let whole = manners.tag.map { [(seen: seen, tag: $0)] } ?? []
        guard let row = view as? NSSegmentedControl else { return whole }
        return whole
            + manners.choices.filter { row.isEnabled(forSegment: $0.key) }.map {
                (KeyFinder.choice($0.key, of: row).intersection(seen), $0.value)
            }.filter { $0.0.width >= 6 && $0.0.height >= 6 }
    }

    /// The part of a view that shows and can be pressed.
    private static func inSight(_ view: NSView) -> NSRect? {
        guard !view.isHiddenOrHasHiddenAncestor, (view as? NSControl)?.isEnabled != false else { return nil }
        var above: NSView? = view
        while let current = above {
            if current.alphaValue < 0.1 { return nil }
            above = current.superview
        }
        let seen = view.seenRect
        return seen.width >= 6 && seen.height >= 6 ? seen : nil
    }

    /// Whether keys pressed now reach this window, and not a popover over it or the window under it.
    /// While another program has the keyboard every window goes on showing what it would do with it.
    func hasTheKeyboard(_ window: NSWindow) -> Bool {
        (window.isKeyWindow || NSApp.keyWindow == nil) && window.keyboardHolder === window
    }

    /// The numbers on rows leave while the rows go by, and come back when they stand still.
    func scrolls(_ on: Bool) {
        guard isScrolling != on else { return }
        isScrolling = on
        look(now: true)
    }

    /// Where each cap of a window stands and how much of it stands on words, for a check.
    func standing(in window: NSWindow) -> [(worn: Worn, spot: SplitRect, covered: Double)] {
        guard let overlay = KeyOverlay.over(window) else { return [] }
        let shown = worn(in: window)
        laid = [:]
        _ = dress(window, overlay, in: shown, at: ProcessInfo.processInfo.systemUptime)
        let words = KeyInk.near(shown.map(\.frame), in: window, on: overlay).words
        return zip(shown, laid[ObjectIdentifier(window)]?.spots ?? []).compactMap { worn, spot in
            spot.map { (worn, $0, KeyCapLayout.covered($0, by: words) / ($0.width * $0.height)) }
        }
    }
}
