import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Keys shown where they act: letters over everything a pointer could press while a hand asks for
/// them, and, when the person wants them there, every control wearing the key it answers to. One
/// layer serves every window and popover. It draws over what is there, so nothing moves to make room.
final class KeyLayer: @unchecked Sendable {
    static let shared = KeyLayer()

    /// One control that has been given letters.
    private struct Mark {
        var target: KeyTarget
        /// What it was when it was given them.
        let bearer: KeyHints.Bearer
        /// Where its letters go, from the control's own corner, so they stay on it when it scrolls.
        let offset: (x: Double, y: Double)
        let size: KeyCapLayout.Size
    }

    private struct Round {
        var hints: KeyHints
        var marks: [Mark]
        let native: Gtk.WeakWidget
        let window: Gtk.WeakWidget
        /// How often what is gone has been looked for since something last went.
        var looks = 0
        var isLooking = false
        /// Which time letters went up this is.
        let number: Int
    }

    /// The keys as they are bound, which the main window hands over each time they are read.
    var shortcuts = ShortcutSet.build(overrides: [:])
    /// What a control's cap reads, from the shortcut it is named after and where the keyboard is
    /// now. Nothing when no key does it from there.
    var legend: ((UnsafeMutablePointer<GtkWidget>, String) -> String?)?
    /// The key a control's hover help says, whichever way the keyboard is being used now.
    var spoken: ((UnsafeMutablePointer<GtkWidget>, String) -> String?)?
    /// Controls that stand for a shortcut by where they are now, such as the third chat in the list.
    var numbered: ((UnsafeMutablePointer<GtkWidget>) -> [KeyTarget.Tag])?
    /// Drawings with parts that are pressed one by one.
    let drawings = KeyDrawings()
    /// Things a pointer reaches by resting on them, which no widget on the surface stands for.
    var extras: ((UnsafeMutablePointer<GtkWidget>) -> [KeyTarget])?

    private var round: Round?
    private var rounds = 0
    private(set) var showsCaps = false
    /// The first key of a sequence pressed in a window that has no keys of its own.
    var held: [KeyChord] = []
    private var ways: [UInt: Way] = [:]
    /// The windows a key can be recorded in, each with whether one is being recorded now.
    var spared: [(window: Gtk.WeakWidget, records: () -> Bool)] = []
    /// The windows whose words go with them, each with whether there are any to lose now.
    var guarded: [(window: Gtk.WeakWidget, hasWords: () -> Bool)] = []
    /// The field Escape last took the keyboard off, which the key that starts writing gives it back
    /// to.
    var left: Gtk.WeakWidget?
    /// Whether the last thing the person used was the keyboard. While it is, every window shows
    /// where the keyboard is, one opened by a key from the start.
    var handIsOnKeys = false
    /// Windows where typing anywhere starts a search.
    var searched: [Gtk.WeakWidget] = []
    /// Told when caps on controls went on or off, for a switch that shows which.
    var capsMoved: (() -> Void)?

    private struct Way {
        let widget: Gtk.WeakWidget
        let take: () -> Void
        /// What letting go of it comes to, for a control that is held rather than pressed.
        var release: (() -> Void)?
    }

    /// The letters that stand on controls, each because it presses that one from anywhere.
    private var written: [UInt: (widget: Gtk.WeakWidget, letter: Character)] = [:]

    /// The key that is holding a control down, and what letting go of it comes to.
    private var grip: (keyval: UInt32, release: () -> Void)?

    /// One key a control wears, and where its control was when it was set down.
    struct Worn: Equatable {
        let id: String
        let cap: String
        let frame: SplitRect
        let style: KeyCapLayout.Style
    }

    /// The caps of one surface as they were last set down. They are asked for on every frame it
    /// draws, so they are kept while the same controls stand in the same places, but only for a
    /// second: the words around a control change without it moving.
    private struct Laid {
        let worn: [Worn]
        let spots: [SplitRect?]
        let at: UInt64
        var isOld: Bool { DispatchTime.now().uptimeNanoseconds - at > 1_000_000_000 }
    }

    private var laid: [UInt: Laid] = [:]
    private var isSettling = false
    private var surfaceKeys: [String: SurfaceKey?] = [:]

    /// The key a tag stands for when it is one of a surface's own, read once: tags are asked about
    /// on every frame that shows them.
    func surfaceKey(_ tag: String) -> SurfaceKey? {
        if let known = surfaceKeys[tag] { return known }
        let key = SurfaceKey(name: tag)
        surfaceKeys[tag] = .some(key)
        return key
    }

    var isHinting: Bool { round != nil }

    func install() {
        tailscode_tip_keys { widget in
            widget.flatMap { KeyLayer.shared.keyInHelp(of: $0) }.flatMap { g_strdup($0) }
        }
        tailscode_keylayer_install(
            TailscodeKeyLayer(
                opened: { window in
                    guard let window else { return }
                    KeyLayer.shared.watch(window)
                },
                paint: { native, snapshot in
                    guard let native, let snapshot else { return }
                    KeyLayer.shared.paint(native, on: PaintSnapshot(raw: snapshot, widget: native))
                },
                unread: { menu, keyval, state in
                    guard let menu else { return 0 }
                    return KeyLayer.shared.readsLeftover(keyval: keyval, state: state.rawValue, menu: menu) ? 1 : 0
                }))
        showsCaps = Preferences.showsKeys
        light(nil)
    }

    /// Says what giving this control the keyboard comes to, where that is more than its focus: a
    /// prompt box has to start typing.
    func entering(_ widget: UnsafeMutablePointer<GtkWidget>, _ take: @escaping () -> Void) {
        add(Way(widget: Gtk.WeakWidget(widget), take: take), for: widget)
    }

    /// Says that this control answers a press that lasts: the last of its letters holds it for as
    /// long as the key is down.
    func holding(
        _ widget: UnsafeMutablePointer<GtkWidget>, down: @escaping () -> Void, up: @escaping () -> Void
    ) {
        add(Way(widget: Gtk.WeakWidget(widget), take: down, release: up), for: widget)
    }

    private func add(_ way: Way, for widget: UnsafeMutablePointer<GtkWidget>) {
        ways = ways.filter { $0.value.widget.widget != nil }
        ways[UInt(bitPattern: widget)] = way
    }

    /// Says that this control has the key that presses it written on it, which is then what chooses it
    /// while letters are up as well.
    func writes(_ key: String, on widget: UnsafeMutablePointer<GtkWidget>) {
        guard key.count == 1, let letter = key.first, letter.isLetter else { return }
        written = written.filter { $0.value.widget.widget != nil }
        written[UInt(bitPattern: widget)] = (Gtk.WeakWidget(widget), letter)
    }

    private func letter(on target: KeyTarget) -> Character? {
        guard let widget = target.widget.widget, let known = written[UInt(bitPattern: widget)],
            known.widget.widget == widget
        else { return nil }
        return known.letter
    }

    /// Has the key that is down hold something until it is let go of, or until another key or a press
    /// says something else.
    func grip(by keyval: UInt32, release: @escaping () -> Void) {
        guard let key = KeyChord.canonical(keyval: keyval, state: 0)?.keyval else { return }
        grip = (key, release)
    }

    /// A key while one is holding a control: the one that holds it says nothing more until it is
    /// let go, and any other lets go first and then means what it always does.
    func grips(_ chord: KeyChord) -> Bool {
        guard let grip else { return false }
        if chord.keyval == grip.keyval { return true }
        letGo()
        return false
    }

    func keyReleased(_ keyval: UInt32) {
        guard let grip, KeyChord.canonical(keyval: keyval, state: 0)?.keyval == grip.keyval else { return }
        letGo()
    }

    func letGo() {
        let release = grip?.release
        grip = nil
        release?()
    }

    /// Puts letters on everything that can be pressed in the window, or in the popover that has the
    /// keyboard there. Whether there was anything to put them on.
    @discardableResult
    func begin(in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        leave()
        guard letters(in: window) else { return false }
        let number = rounds
        Gtk.after(UInt32(KeyHints.secondLook * 1000)) { [weak self] in
            Gtk.onMain { [weak self] in self?.lookOver(number) }
        }
        return true
    }

    /// Gives letters to what was not there yet when they went up, or had no place yet, which gives
    /// everything new ones: not once one has been typed, and never a second time, when they are being
    /// read.
    private func lookOver(_ number: Int) {
        guard let current = round, current.number == number, current.hints.typed.isEmpty, let window = current.window.widget,
            let native = current.native.widget
        else { return }
        seek()
        let known = Set((round?.marks ?? []).compactMap { $0.target.isThere ? $0.target.widget.widget : nil })
        guard targets(on: native).contains(where: { $0.widget.widget.map { !known.contains($0) } ?? false }) else { return }
        leave()
        _ = letters(in: window)
    }

    private func letters(in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        let native = tailscode_key_popover(window) ?? window
        let found = targets(on: native)
        guard !found.isEmpty else { return false }
        let targets = KeyHints.order(found.map(\.frame), turns: found.map(\.turn)).map { found[$0] }
        let hints = KeyHints(written: targets.map(letter))
        let caps = zip(hints.labels, targets).map { label, target in
            KeyCapLayout.Cap(Self.size(of: label, on: native, style: .hint), on: target.frame, style: .hint)
        }
        rounds += 1
        round = Round(
            hints: hints,
            marks: zip(targets, zip(caps, KeyCapLayout.place(caps, in: Self.bounds(native)))).map { target, place in
                let corner = target.corner(on: native)
                return Mark(
                    target: target, bearer: target.bearer, offset: (place.1.x - corner.x, place.1.y - corner.y), size: place.0.size)
            },
            native: Gtk.WeakWidget(native), window: Gtk.WeakWidget(window), number: rounds)
        Gtk.addClass(native, Self.hinting)
        light(native)
        return true
    }

    private func targets(on native: UnsafeMutablePointer<GtkWidget>) -> [KeyTarget] {
        KeyTarget.all(on: native) + drawings.targets(on: native) + (extras?(native) ?? [])
    }

    /// Looks for what was made again since the letters were put up, in a moment, when it has been laid out:
    /// a few times when it is nowhere to be found, for a list can take a while to put its rows back.
    private func seekSoon() {
        guard let current = round, !current.isLooking, current.looks < 20 else { return }
        round?.isLooking = true
        round?.looks += 1
        Gtk.after(current.looks == 0 ? 20 : 150) { [weak self] in
            Gtk.onMain { [weak self] in
                self?.round?.isLooking = false
                self?.seek()
            }
        }
    }

    /// Gives the letters of what was made again to what stands for it now.
    private func seek() {
        guard var current = round, let native = current.native.widget else { return }
        let gone = current.marks.indices.filter { !current.marks[$0].target.isThere }
        guard !gone.isEmpty else { return }
        let kept = Set(current.marks.compactMap { $0.target.isThere ? $0.target.widget.widget : nil })
        let found = targets(on: native).filter { target in target.widget.widget.map { !kept.contains($0) } ?? false }
        for (index, place) in zip(gone, KeyHints.find(gone.map { current.marks[$0].bearer }, among: found.map(\.bearer))) {
            guard let place else { continue }
            current.marks[index].target = found[place]
            current.looks = 0
        }
        round = current
        light(native)
    }

    /// Worn by a surface while its letters are up, so a control that shows only under a pointer is
    /// there to be read before it is chosen.
    static let hinting = "key-hinting"

    /// Takes the letters away. Whether there were any.
    @discardableResult
    func leave() -> Bool {
        guard let native = round?.native else { return false }
        round = nil
        if let widget = native.widget { Gtk.removeClass(widget, Self.hinting) }
        light(native.widget)
        return true
    }

    /// A key while letters are up, which are the only thing it can be about: whether it was taken.
    /// One that is not theirs takes them away and is spent on that, unless it was held with Control
    /// or Alt, which goes on to mean what it always does.
    func take(_ chord: KeyChord) -> Bool {
        guard var current = round else { return false }
        let answer = current.hints.press(chord)
        round = current
        switch answer {
        case .narrowed, .ignored: light(current.native.widget)
        case .left:
            leave()
            return !chord.control && !chord.alt
        case .chosen(let index, let menu):
            seek()
            let target = round?.marks[index].target
            leave()
            if let target { press(target, menu: menu, by: chord.keyval) }
        }
        return true
    }

    private func press(_ target: KeyTarget, menu: Bool, by keyval: UInt32) {
        guard let widget = target.widget.widget, gtk_widget_get_mapped(widget) != 0 else { return }
        if menu, let open = target.menu { return open() }
        if let run = target.run { return run() }
        if menu, tailscode_key_menu(widget) != 0 { return }
        if let way = ways[UInt(bitPattern: widget)], way.widget.widget == widget {
            if let release = way.release { grip(by: keyval, release: release) }
            return way.take()
        }
        tailscode_key_press(widget, target.deed, target.link)
    }

    /// The letters each control on screen has, and what the control is, for a check.
    var readout: [(label: String, words: String)] {
        guard let round else { return [] }
        return zip(round.hints.labels, round.marks).map { ($0, $1.target.words) }
    }

    func showCaps(_ on: Bool) {
        guard on != showsCaps else { return }
        Preferences.setShowsKeys(on)
        showsCaps = on
        laid = [:]
        light(nil)
        for window in Self.windows { gtk_widget_queue_draw(window) }
        capsMoved?()
    }

    /// Draws every window again, after something the caps depend on has changed.
    func refresh() {
        guard showsCaps, round == nil else { return }
        laid = [:]
        for window in Self.windows { gtk_widget_queue_draw(window) }
    }

    static var windows: [UnsafeMutablePointer<GtkWidget>] {
        let list = gtk_window_list_toplevels()
        defer { g_list_free(list) }
        var found: [UnsafeMutablePointer<GtkWidget>] = []
        var node = list
        while let current = node {
            if let data = current.pointee.data, gtk_widget_get_mapped(ptr(data)) != 0 { found.append(ptr(data)) }
            node = current.pointee.next
        }
        return found
    }

    /// The key hover help says beside its words, for a control or the group it is the whole of.
    private func keyInHelp(of widget: UnsafeMutablePointer<GtkWidget>) -> String? {
        let id = tailscode_key_tag_of(widget) ?? gtk_widget_get_parent(widget).flatMap { tailscode_key_tag_of($0) }
        return id.flatMap { spoken?(widget, String(cString: $0)) }
    }

    /// Everything that shows a key on this surface now, and the key.
    func worn(on native: UnsafeMutablePointer<GtkWidget>) -> [Worn] {
        guard let legend, hasTheKeyboard(native) else { return [] }
        return (KeyTarget.tagged(on: native) + (numbered?(native) ?? [])).compactMap { tag in
            legend(tag.widget, tag.id).map { Worn(id: tag.id, cap: $0, frame: tag.frame, style: tag.style) }
        }
    }

    /// Whether keys pressed now reach this surface. While another program has the keyboard every
    /// window goes on showing what it would do with it.
    private func hasTheKeyboard(_ native: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard let root = gtk_widget_get_root(native) else { return false }
        if gtk_window_is_active(ptr(UnsafeMutableRawPointer(root))) != 0 { return true }
        return !Self.windows.contains { gtk_window_is_active(ptr($0)) != 0 }
    }

    /// Where the caps stand, nothing for one that would only hide what is there.
    private func spots(for worn: [Worn], on native: UnsafeMutablePointer<GtkWidget>) -> [SplitRect?] {
        let key = UInt(bitPattern: native)
        if let known = laid[key], known.worn == worn, !known.isOld {
            settle(native)
            return known.spots
        }
        let caps = worn.map { KeyCapLayout.Cap(Self.size(of: $0.cap, on: native, style: .key), on: $0.frame, style: $0.style) }
        let spots = KeyCapLayout.placeClear(
            caps, in: Self.bounds(native), around: Self.ground(near: worn.map(\.frame), on: native))
        if laid.count > 8 { laid = [:] }
        laid[key] = Laid(worn: worn, spots: spots, at: DispatchTime.now().uptimeNanoseconds)
        return spots
    }

    /// Draws a surface once more after it has come to rest, so the last words to change are the
    /// ones its caps are clear of.
    private func settle(_ native: UnsafeMutablePointer<GtkWidget>) {
        guard !isSettling else { return }
        isSettling = true
        let hold = Gtk.WeakWidget(native)
        Gtk.after(1050) {
            Gtk.onMain {
                KeyLayer.shared.isSettling = false
                guard KeyLayer.shared.showsCaps, let native = hold.widget else { return }
                gtk_widget_queue_draw(native)
            }
        }
    }

    /// Where the words and pictures around these controls are, and the other buttons.
    static func ground(near frames: [SplitRect], on native: UnsafeMutablePointer<GtkWidget>) -> KeyCapLayout.Ground {
        let near = frames.map { TailscodeKeyArea(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        var ground = KeyCapLayout.Ground()
        withUnsafeMutablePointer(to: &ground) { ground in
            tailscode_key_ground(
                native, near, Int32(near.count), 20,
                { matter, x, y, width, height, data in
                    guard let ground = data?.assumingMemoryBound(to: KeyCapLayout.Ground.self) else { return }
                    let place = SplitRect(x: x, y: y, width: width, height: height)
                    switch matter {
                    case TAILSCODE_KEY_COVER: ground.pointee.hide(under: place)
                    case TAILSCODE_KEY_BUTTON: ground.pointee.controls.append(place)
                    default: ground.pointee.words.append(place)
                    }
                }, ground)
        }
        return ground
    }

    private func light(_ native: UnsafeMutablePointer<GtkWidget>?) {
        tailscode_keylayer_light(round != nil || showsCaps ? 1 : 0)
        if let native { gtk_widget_queue_draw(native) }
    }

    private func paint(_ native: UnsafeMutablePointer<GtkWidget>, on snapshot: PaintSnapshot) {
        if let round {
            if round.native.widget == native { paint(round, native, snapshot) }
        } else if showsCaps {
            paintCaps(native, snapshot)
        }
    }

    private func paint(_ round: Round, _ native: UnsafeMutablePointer<GtkWidget>, _ snapshot: PaintSnapshot) {
        let palette = MatrixTheme.palette
        let fill = PartyInk(hex: palette.accent)
        let ink = PartyInk(hex: palette.onAccent)
        if round.marks.contains(where: { !$0.target.isThere }) { seekSoon() }
        for (index, mark) in round.marks.enumerated() where round.hints.remains(index) {
            guard let widget = mark.target.widget.widget, gtk_widget_get_mapped(widget) != 0,
                let corner = KeyTarget.corner(of: widget, on: native)
            else { continue }
            let rect = PaintRect(
                x: corner.x + mark.offset.x, y: corner.y + mark.offset.y, width: mark.size.width,
                height: mark.size.height)
            Self.fill(
                PaintRect(x: rect.x - 1, y: rect.y, width: rect.width + 2, height: rect.height + 2), snapshot, radius: 5,
                ink: .black, alpha: 0.35)
            Self.fill(rect, snapshot, radius: 4, ink: fill, alpha: 1)
            let label = round.hints.labels[index]
            let typed = String(label.prefix(round.hints.typed.count))
            let start = Self.words(typed, on: native, style: .hint).width
            Self.write(typed, in: rect, at: 0, on: native, snapshot, style: .hint, ink: ink, alpha: 0.45)
            Self.write(
                String(label.dropFirst(typed.count)), in: rect, at: start, on: native, snapshot, style: .hint, ink: ink,
                alpha: 1)
        }
    }

    private func paintCaps(_ native: UnsafeMutablePointer<GtkWidget>, _ snapshot: PaintSnapshot) {
        let worn = worn(on: native)
        guard !worn.isEmpty else { return }
        let spots = spots(for: worn, on: native)
        let palette = MatrixTheme.palette
        let fill = PartyInk(hex: palette.canvasRaised)
        let edge = PartyInk(hex: palette.textDim)
        let ink = PartyInk(hex: palette.text)
        for case (let index, let spot?) in spots.enumerated() {
            let rect = PaintRect(x: spot.x, y: spot.y, width: spot.width, height: spot.height)
            Self.fill(
                PaintRect(x: rect.x, y: rect.y + 1, width: rect.width, height: rect.height), snapshot, radius: 4,
                ink: edge, alpha: 0.9)
            Self.fill(rect, snapshot, radius: 4, ink: fill, alpha: 1)
            Self.rim(rect, snapshot, radius: 4, ink: edge, alpha: 0.8)
            Self.write(worn[index].cap, in: rect, at: nil, on: native, snapshot, style: .key, ink: ink, alpha: 1)
        }
    }

    private static func fill(_ rect: PaintRect, _ snapshot: PaintSnapshot, radius: Double, ink: PartyInk, alpha: Double) {
        tailscode_key_fill(
            snapshot.raw, rect.x, rect.y, rect.width, rect.height, radius, ink.red, ink.green, ink.blue, alpha)
    }

    private static func rim(_ rect: PaintRect, _ snapshot: PaintSnapshot, radius: Double, ink: PartyInk, alpha: Double) {
        tailscode_key_rim(
            snapshot.raw, rect.x, rect.y, rect.width, rect.height, radius, 1, ink.red, ink.green, ink.blue, alpha)
    }

    /// A cap's type, as a share of the window's own.
    private static func type(_ style: KeyCapLayout.Style) -> Double { style == .hint ? 0.86 : 0.7 }

    private static func words(
        _ text: String, on native: UnsafeMutablePointer<GtkWidget>, style: KeyCapLayout.Style
    ) -> (width: Double, height: Double) {
        guard !text.isEmpty else { return (0, 0) }
        var width = 0.0
        var height = 0.0
        tailscode_key_text_size(native, text, type(style), &width, &height)
        return (width, height)
    }

    /// The room beside the words of a cap, as a share of its height.
    private static let inset = 0.225

    private static func size(
        of text: String, on native: UnsafeMutablePointer<GtkWidget>, style: KeyCapLayout.Style
    ) -> KeyCapLayout.Size {
        let words = words(text, on: native, style: style)
        let height = words.height.rounded(.up)
        return KeyCapLayout.Size(width: max(height, words.width.rounded(.up) + height * inset * 2), height: height)
    }

    /// Writes into a cap, `start` along its words, or in its middle.
    private static func write(
        _ text: String, in rect: PaintRect, at start: Double?, on native: UnsafeMutablePointer<GtkWidget>,
        _ snapshot: PaintSnapshot, style: KeyCapLayout.Style, ink: PartyInk, alpha: Double
    ) {
        guard !text.isEmpty else { return }
        let words = words(text, on: native, style: style)
        let x = start.map { rect.x + rect.height * inset + $0 } ?? rect.x + (rect.width - words.width) / 2
        tailscode_key_text(
            snapshot.raw, native, text, type(style), x, rect.y + (rect.height - words.height) / 2, ink.red, ink.green,
            ink.blue, alpha)
    }

    /// Where each cap of a surface stands and how much of it stands on words, for a check.
    func standing(on native: UnsafeMutablePointer<GtkWidget>) -> [(worn: Worn, spot: SplitRect, covered: Double)] {
        let shown = worn(on: native)
        laid = [:]
        let spots = spots(for: shown, on: native)
        let words = Self.ground(near: shown.map(\.frame), on: native).words
        return zip(shown, spots).compactMap { worn, spot in
            spot.map { (worn, $0, KeyCapLayout.covered($0, by: words) / ($0.width * $0.height)) }
        }
    }

    /// How long finding the caps of a surface and a place for each of them takes, for a check.
    func timing(on native: UnsafeMutablePointer<GtkWidget>) -> (found: Double, laid: Double) {
        func milliseconds(_ work: () -> Void) -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            for _ in 0..<200 { work() }
            return Double(DispatchTime.now().uptimeNanoseconds - start) / 200_000_000
        }
        let shown = worn(on: native)
        return (
            milliseconds { _ = self.worn(on: native) },
            milliseconds {
                self.laid = [:]
                _ = self.spots(for: shown, on: native)
            }
        )
    }

    private static func bounds(_ native: UnsafeMutablePointer<GtkWidget>) -> SplitRect {
        SplitRect(
            x: 0, y: 0, width: Double(gtk_widget_get_width(native)), height: Double(gtk_widget_get_height(native)))
    }
}
