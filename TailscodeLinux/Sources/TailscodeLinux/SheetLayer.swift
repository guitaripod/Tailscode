import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Where a Tab goes while a sheet is up. A sheet traps focus: a Tab inside a popover the sheet
/// opened belongs to that popover, a Tab that moves inside the sheet is the ordinary one, and a Tab
/// that would leave the sheet wraps to its other end rather than reaching a conversation nobody
/// can see the focus of.
enum StudioSheetTab: Equatable {
    case leaveToPopover
    case moveWithin
    case wrap

    /// The route for a Tab given where focus is and whether moving it inside the sheet succeeded.
    static func route(inPopover: Bool, moved: Bool) -> StudioSheetTab {
        if inPopover { return .leaveToPopover }
        return moved ? .moveWithin : .wrap
    }
}

/// One sheet's host, with nothing in it that is the Studio's or the viewer's: the scrim, the frame
/// from Core's geometry at this layer's depth, the edge, the translation motion, the state machine,
/// the focus it takes and gives back, the accessible dialog and the key rules every sheet shares.
/// What is *inside* — a toolbar and a body — is handed in by whoever owns the layer.
///
/// A layer stacked on another sits at depth 1 while the one beneath is up, so its frame is pushed
/// in by Core and the Studio's edge shows above it, and at depth 0 when it is alone.
///
/// A layer is laid out at its final size before it moves and is moved as one layer, a translation
/// inside a `GtkFixed` which is drawn and picked at the new place and never measured again, so
/// nothing inside re-wraps while it travels.
final class SheetLayer: @unchecked Sendable {
    private let stackedOn: [SheetLayer]
    private let overlay: UnsafeMutablePointer<GtkWidget>
    private let content: UnsafeMutablePointer<GtkWidget>
    private var covered: UnsafeMutablePointer<GtkWidget>?
    private let window: UnsafeMutablePointer<GtkWidget>
    private let titlebar: @Sendable () -> Double
    private let scrim = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0)!
    private let scrimFill: UnsafeMutablePointer<GtkWidget>?
    private let host = gtk_fixed_new()!
    private let sheet: UnsafeMutablePointer<GtkWidget>
    private let clip = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0)!
    private var installedBar: UnsafeMutablePointer<GtkWidget>?
    private var installedBody: UnsafeMutablePointer<GtkWidget>?
    private var opener: UnsafeMutablePointer<GtkWidget>?
    private var tick: guint = 0
    private var motionReduced = false
    private var leaving = false

    /// How a sheet comes and goes: rising from below the window as the Studio does; in place,
    /// where it only fades and whoever owns it flies something over it (`PictureFlight`); or at
    /// once, at rest in the first frame after the press, for a list a hand is already reaching
    /// into. A sheet that came at once leaves as a risen one does.
    enum Arrival {
        case rise
        case inPlace
        case atOnce
    }

    /// Chosen by the owner before a show or a dismissal; a sheet rises unless told otherwise.
    var arrival: Arrival = .rise
    /// How long an in-place sheet takes to come and to go.
    var inPlaceSpans: (arriving: Double, leaving: Double) = (
        PictureFlight.openDuration, PictureFlight.closeDuration
    )
    /// Every frame of an in-place sheet: how present it is on a straight clock, and whether it is
    /// arriving. The owner draws what flies and fades its own words from this.
    var onPresence: ((Double, Bool) -> Void)?
    /// The sheet has come to rest, open.
    var onArrived: (() -> Void)?

    private(set) var state: StudioSheetState = .closed
    private(set) var frame = StudioSheetGeometry.frame(windowWidth: 0, windowHeight: 0, titlebar: 0)
    private(set) var progress: Double = 0

    /// What the log calls this sheet.
    var name = "sheet"
    /// Appended to the log line of a show, so a lane or a picture is named without a dump of an enum.
    var detail: () -> String = { "" }
    /// Before the layer starts to show anything: the window drops a half-typed chord here.
    var onRise: (@Sendable () -> Void)?
    /// The widgets are on screen and the layer is about to move: the content builds what it shows.
    var prepare: (() -> Void)?
    /// The sheet was asked for while it was already up: the content changes what it shows, no motion.
    var retarget: (() -> Void)?
    /// The first frame is under way: the content takes the keyboard.
    var focusInitial: (() -> Void)?
    /// The sheet starts to leave.
    var willLeave: (() -> Void)?
    /// The sheet has gone and nothing of it is on screen: the content lets go of what it built.
    var onClosed: (() -> Void)?
    /// The room standing ready was laid out for a window of another size than the one before.
    var onStood: (() -> Void)?
    /// Whether the installed room is laid out behind the window, waiting for a press.
    private(set) var isStanding = false
    private var restanding = 0
    /// A key while this layer owns the keyboard; the stack asks the topmost layer that does.
    var keys: ((UInt32, UInt32) -> Bool)?

    /// - Parameters:
    ///   - stackedOn: the layers this one stands on when one is up, none for a bottom layer.
    ///   - content: what the bottom layer covers: everything in the window.
    init(
        stackedOn: [SheetLayer] = [], overlay: UnsafeMutablePointer<GtkWidget>,
        content: UnsafeMutablePointer<GtkWidget>, window: UnsafeMutablePointer<GtkWidget>,
        titlebar: @escaping @Sendable () -> Double
    ) {
        self.stackedOn = stackedOn
        self.overlay = overlay
        self.content = content
        self.window = window
        self.titlebar = titlebar
        sheet = tailscode_box_new_with_role(
            GTK_ORIENTATION_VERTICAL, 0, GTK_ACCESSIBLE_ROLE_DIALOG)!
        scrimFill = !stackedOn.isEmpty ? gtk_box_new(GTK_ORIENTATION_VERTICAL, 0) : nil
        build()
    }

    private func build() {
        gtk_widget_set_hexpand(scrim, 1)
        gtk_widget_set_vexpand(scrim, 1)
        gtk_widget_set_visible(scrim, 0)
        gtk_widget_set_opacity(scrim, 0)
        if let scrimFill {
            Gtk.addClass(scrimFill, "studio-scrim")
            gtk_widget_set_hexpand(scrimFill, 1)
            gtk_widget_set_vexpand(scrimFill, 1)
            gtk_box_append(ptr(scrim), scrimFill)
        } else {
            Gtk.addClass(scrim, "studio-scrim")
        }
        Gtk.onPrimaryRelease(scrim) { [weak self] in
            Gtk.onMain { [weak self] in self?.dismiss() }
        }
        Gtk.setHidden(scrim, true)
        tailscode_pad_overlook(scrim)
        gtk_overlay_add_overlay(op(overlay), scrim)

        gtk_widget_set_halign(host, GTK_ALIGN_START)
        gtk_widget_set_valign(host, GTK_ALIGN_START)
        gtk_widget_set_visible(host, 0)
        gtk_overlay_add_overlay(op(overlay), host)

        Gtk.addClass(sheet, "studio-sheet")
        tailscode_key_set_cover(sheet)
        gtk_fixed_put(ptr(host), sheet, 0, 0)
        Gtk.addClass(clip, "studio-sheet-clip")
        gtk_widget_set_overflow(clip, GTK_OVERFLOW_HIDDEN)
        gtk_widget_set_hexpand(clip, 1)
        gtk_widget_set_vexpand(clip, 1)
        gtk_box_append(ptr(sheet), clip)
    }

    /// Names the sheet for assistive technology, which announces it as a dialog.
    func setDialogName(_ text: String) {
        tailscode_set_accessible_label(sheet, text)
    }

    /// Adds a class to the sheet, for a content that paints its own canvas.
    func addSheetClass(_ name: String) {
        Gtk.addClass(sheet, name)
    }

    /// Puts a toolbar and a body into the sheet. They stay until `uninstall`.
    func install(
        toolbar: UnsafeMutablePointer<GtkWidget>, body: UnsafeMutablePointer<GtkWidget>
    ) {
        uninstall()
        installedBar = toolbar
        installedBody = body
        gtk_box_append(ptr(clip), toolbar)
        gtk_box_append(ptr(clip), body)
    }

    func uninstall() {
        standDown()
        if let bar = installedBar { gtk_box_remove(ptr(clip), bar) }
        if let body = installedBody { gtk_box_remove(ptr(clip), body) }
        installedBar = nil
        installedBody = nil
    }

    /// Lays the installed room out where it will stand, styled, measured and allocated, with none
    /// of it on screen, in the keyboard's reach or read out: a press then only has to show it. The
    /// host is a visible widget whose parent is told not to draw it, which is the one state GTK
    /// keeps laid out while it stays unmapped.
    func standReady() {
        guard state == .closed, !isStanding, installedBody != nil else { return }
        isStanding = true
        gtk_widget_set_child_visible(host, 0)
        gtk_widget_set_can_focus(host, 0)
        Gtk.setHidden(host, true)
        gtk_widget_set_visible(host, 1)
        tailscode_fixed_place(host, sheet, 0, 0)
        layOut()
        onStood?()
    }

    /// Takes the waiting room out of the layout, as every closed sheet is.
    private func standDown() {
        guard isStanding else { return }
        gtk_widget_set_visible(host, 0)
        stepForward()
    }

    /// The waiting room becomes an ordinary one: drawn, focusable and read out.
    private func stepForward() {
        guard isStanding else { return }
        isStanding = false
        restanding += 1
        gtk_widget_set_child_visible(host, 1)
        gtk_widget_set_can_focus(host, 1)
        Gtk.setHidden(host, false)
    }

    /// A window being resized does not lay out a room nobody sees at every size on the way: the
    /// room steps out of the layout and stands again once the size has held still.
    private func restand() {
        gtk_widget_set_visible(host, 0)
        restanding += 1
        let turn = restanding
        Gtk.after(Self.restandDelay) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.isStanding, self.restanding == turn else { return }
                self.isStanding = false
                self.standReady()
            }
        }
    }

    private static let restandDelay: UInt32 = 350

    var isUp: Bool { state != .closed }

    /// How far in the sheet sits: 1 while the layer beneath it is up, otherwise 0.
    var depth: Int { under == nil ? 0 : 1 }

    /// The sheet this one stands on right now.
    private var under: SheetLayer? { stackedOn.last { $0.isUp } }

    /// What this sheet hides from the pointer and from assistive technology while it is up: the
    /// sheet beneath it when there is one, the window's content otherwise.
    private var beneath: UnsafeMutablePointer<GtkWidget> {
        if let under { return under.host }
        return content
    }

    var capturesKeys: Bool { state.capturesKeys }

    func present() {
        apply(.show(lane: .image))
    }

    func dismiss() {
        apply(.dismiss)
    }

    /// Takes the sheet away with no motion at all, for a sheet another one needs the layer of.
    func closeNow() {
        guard state != .closed else { return }
        stopClock()
        AppLog.write(.ui, "\(name) sheet closed at once: \(state) -> closed")
        state = .closed
        returnKeyboard()
        finishedClosing()
    }

    /// What the log says about an event, never a dump of the enum.
    private static func words(for event: StudioSheetEvent) -> String {
        switch event {
        case .show: return "show"
        case .dismiss: return "dismiss"
        case .finished: return "finished"
        }
    }

    /// Every transition goes through the state machine in Core. Its `show` carries a Studio lane
    /// that a layer has no use for; what a show means is the content's, so the content reads it
    /// from the effect and this host only ever asks for "rise" or "stay".
    private func apply(_ event: StudioSheetEvent) {
        let before = state
        let result = state.reduced(by: event)
        state = result.state
        if event != .finished {
            let extra = event == .dismiss ? "" : detail()
            AppLog.write(
                .ui,
                "\(name) sheet \(Self.words(for: event))\(extra.isEmpty ? "" : " " + extra): \(before) -> \(state)"
            )
        }
        switch result.effect {
        case .none:
            if before != state, state == .closed { finishedClosing() }
        case .animateIn:
            rise()
        case .changeLane:
            retarget?()
        case .animateOut:
            willLeave?()
            returnKeyboard()
            run(to: 0, opening: false)
            Trace.mark("\(name) dismiss")
        }
    }

    /// A rise out of a closed sheet or out of one that is leaving: the second keeps what it built
    /// and starts from wherever the motion had got to.
    private func rise() {
        if let stale = opener { g_object_unref(UnsafeMutableRawPointer(stale)) }
        opener = Self.remember(window)
        onRise?()
        stepForward()
        gtk_widget_set_visible(scrim, 1)
        gtk_widget_set_visible(host, 1)
        let hidden = beneath
        covered = hidden
        gtk_widget_set_can_target(hidden, 0)
        Gtk.setHidden(hidden, true)
        prepare?()
        relayout()
        run(to: 1, opening: true)
        Gtk.onMain { [weak self] in self?.focusInitial?() }
    }

    private func finishedClosing() {
        stopClock()
        gtk_widget_set_visible(scrim, 0)
        gtk_widget_set_visible(host, 0)
        if let covered {
            gtk_widget_set_can_target(covered, 1)
            Gtk.setHidden(covered, false)
        }
        covered = nil
        progress = 0
        onClosed?()
    }

    /// The keyboard of what was behind comes back as the sheet is asked to leave, not when it has
    /// gone, so a stray key during the motion reaches whatever is in front again. The window behind
    /// restyles for its focus in the frame before the motion begins (`Link.steady`), where nothing
    /// moves yet, rather than in one of the motion's own.
    private func returnKeyboard() {
        guard let opener else { return }
        self.opener = nil
        defer { g_object_unref(UnsafeMutableRawPointer(opener)) }
        guard gtk_widget_get_root(opener) != nil, gtk_widget_get_mapped(opener) != 0 else { return }
        gtk_window_set_focus(ptr(window), nil)
        gtk_widget_grab_focus(opener)
    }

    private static func remember(_ window: UnsafeMutablePointer<GtkWidget>)
        -> UnsafeMutablePointer<GtkWidget>?
    {
        guard let focused = tailscode_focused_widget(window) else { return nil }
        g_object_ref(UnsafeMutableRawPointer(focused))
        return focused
    }

    /// Puts the sheet where Core says it goes for the window it is in. The sheet is allocated at its
    /// final size here, before any motion, and a resize or a maximise lands here again. A room
    /// that only waits for its press is laid out again once the window has stopped changing size.
    func relayout() {
        if isStanding { restand() } else { layOut() }
    }

    private func layOut() {
        let width = Double(gtk_widget_get_width(overlay))
        let height = Double(gtk_widget_get_height(overlay))
        guard width > 0, height > 0 else { return }
        let bar = titlebar()
        let level = depth
        let next = StudioSheetGeometry.frame(
            windowWidth: width, windowHeight: height, titlebar: bar, depth: level)
        let below = level > 0
            ? StudioSheetGeometry.frame(windowWidth: width, windowHeight: height, titlebar: bar)
            : nil
        guard next != frame || gtk_widget_get_width(sheet) == 0 else { return }
        frame = next
        gtk_widget_set_margin_start(host, Int32(next.x.rounded()))
        gtk_widget_set_margin_top(host, Int32(next.y.rounded()))
        gtk_widget_set_size_request(host, Int32(next.width.rounded()), Int32(next.height.rounded()))
        gtk_widget_set_size_request(sheet, Int32(next.width.rounded()), Int32(next.height.rounded()))
        if let scrimFill {
            Gtk.margins(
                scrimFill, top: Int32((below?.y ?? 0).rounded()), bottom: 0,
                leading: Int32((below?.x ?? 0).rounded()), trailing: Int32((below?.x ?? 0).rounded()))
        }
        place()
    }

    /// Puts the sheet where this presence says: below its rest, with the scrim as dark as it is.
    /// A rising sheet is opaque from its first frame; a leaving one fades over its last share of
    /// travel, so it is nothing by the time it is hidden rather than dipping and vanishing.
    private func place() {
        guard arrival != .inPlace else {
            placeInPlace()
            return
        }
        let solid: Double =
            motionReduced
            ? StudioSheetMotion.sheetOpacity(progress: progress, reduced: true)
            : (leaving ? min(1, max(0, progress / 0.35)) : 1)
        let rise = StudioSheetMotion.translation(
            progress: progress, sheetHeight: frame.height, reduced: motionReduced)
        tailscode_fixed_place(host, sheet, 0, rise.rounded())
        gtk_widget_set_opacity(sheet, solid)
        gtk_widget_set_opacity(
            scrim, StudioSheetMotion.scrimOpacity(progress: progress, appearance: appearance))
    }

    /// An in-place sheet stands where it rests and is only as present as the dark behind a flight:
    /// in before the owner's words when arriving, lifting across most of the way when leaving.
    /// With motion reduced it is a plain cross-fade.
    private func placeInPlace() {
        tailscode_fixed_place(host, sheet, 0, 0)
        let dark =
            motionReduced
            ? min(1, max(0, progress)) : PictureFlight.backdrop(time: progress, opening: !leaving)
        gtk_widget_set_opacity(sheet, dark)
        gtk_widget_set_opacity(scrim, StudioSheetMotion.scrimAlpha(for: appearance) * dark)
        onPresence?(progress, !leaving)
    }

    /// Where a widget of this window stands in the overlay every sheet is laid out in, or nil
    /// when less than `inSight` of it shows through the scrollers it is inside.
    func bounds(of widget: UnsafeMutablePointer<GtkWidget>, inSight: Double = 0)
        -> PictureFlight.Rect?
    {
        var out = [Double](repeating: 0, count: 5)
        guard tailscode_widget_sight_in(widget, overlay, &out) != 0, out[4] >= inSight else {
            return nil
        }
        return PictureFlight.Rect(x: out[0], y: out[1], width: out[2], height: out[3])
    }

    /// Puts a widget over everything in the window, sheets included, without it being measured
    /// or pressed: where an owner draws what flies.
    func float(_ widget: UnsafeMutablePointer<GtkWidget>) {
        gtk_widget_set_can_target(widget, 0)
        gtk_widget_set_can_focus(widget, 0)
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 1)
        gtk_overlay_add_overlay(op(overlay), widget)
        gtk_overlay_set_measure_overlay(op(overlay), widget, 0)
    }

    func unfloat(_ widget: UnsafeMutablePointer<GtkWidget>) {
        gtk_overlay_remove_overlay(op(overlay), widget)
    }

    /// The face of the app the scrim is drawn over, as the desktop resolves it.
    var appearance: StudioSheetAppearance {
        guard let manager = adw_style_manager_get_default() else { return .dark }
        return adw_style_manager_get_dark(manager) != 0 ? .dark : .light
    }

    /// The appearance changed while the sheet was up: the scrim re-resolves to the other face's alpha.
    func rethemed() {
        guard state != .closed else { return }
        place()
    }

    /// Draws the sheet at a presence between 0 (away) and 1 (at rest) with no clock running, for
    /// the headless driver that photographs the middle of the motion.
    func hold(at presence: Double, leaving: Bool = false) {
        stopClock()
        motionReduced = !RepeatingMotion.allowed
        self.leaving = leaving
        progress = min(1, max(0, presence))
        place()
    }

    /// Lets a held sheet carry on to rest.
    func release() {
        guard state == .opening, tick == 0 else { return }
        run(to: 1, opening: true)
    }

    private func run(to target: Double, opening: Bool) {
        stopClock()
        motionReduced = !RepeatingMotion.allowed
        leaving = !opening
        let from = progress
        let distance = abs(target - from)
        guard distance > 0, !(opening && arrival == .atOnce) else {
            settle(target)
            return
        }
        let span = length(opening: opening) * distance
        let link = Link(self, from: from, target: target, opening: opening, span: span)
        _ = Gtk.releaseInstalled
        tick = tailscode_add_owned_tick(
            host,
            { raw in
                guard let raw else { return 0 }
                let link = Unmanaged<Link>.fromOpaque(raw).takeUnretainedValue()
                guard let layer = link.layer else { return 0 }
                return layer.step(link) ? 1 : 0
            }, Unmanaged.passRetained(link).toOpaque())
    }

    /// What one running motion needs between frames: where it started from and is going, how long
    /// it takes and when its first moving frame was drawn. The motion begins once frames come at the
    /// display's pace rather than at the request, so whatever the main loop and the first frames
    /// were busy with — a content's first layout, a decode, the window behind taking the keyboard
    /// back — is not taken out of the motion, which would otherwise jump a third of its way on its
    /// second frame. The clock holds it, and it holds the layer only weakly, so a layer let go of
    /// while its clock runs is a clock that ends on its next frame.
    private final class Link {
        weak var layer: SheetLayer?
        let from: Double
        let target: Double
        let opening: Bool
        let span: Double
        var started: Double?
        private var lastTick: Double?
        private var ticks = 0

        /// How many frames a motion waits for the display's pace before it moves anyway, so a
        /// machine that never keeps up still sees the sheet come and go.
        static let patience = 6

        /// Whether the motion may begin at this frame: never at the first, whose frame lays out
        /// what the request changed, then at the first that came within half a refresh of the one
        /// before it, or after `patience` frames whatever the pace.
        func steady(at now: Double, refresh: Double) -> Bool {
            defer {
                lastTick = now
                ticks += 1
            }
            guard let lastTick else { return false }
            let pace = refresh > 0 ? refresh : 1.0 / 60
            return now - lastTick <= pace * 1.5 || ticks >= Self.patience
        }

        init(_ layer: SheetLayer, from: Double, target: Double, opening: Bool, span: Double) {
            self.layer = layer
            self.from = from
            self.target = target
            self.opening = opening
            self.span = span
        }
    }

    /// One frame of the motion on the display's own clock: the share done follows Core's ease, the
    /// sheet's translation and the scrim's alpha follow the same share, and the frame that reaches
    /// the end settles the state. Returns whether the clock keeps running.
    private func step(_ link: Link) -> Bool {
        let now = Self.now()
        if link.started == nil {
            guard link.steady(at: now, refresh: tailscode_frame_refresh_ms(host) / 1000) else { return true }
            Trace.mark("\(name) first frame")
            link.started = now
            isTravelling = true
        }
        let elapsed = now - (link.started ?? now)
        guard elapsed < link.span else {
            tick = 0
            isTravelling = false
            settle(link.target)
            return false
        }
        let done = elapsed / link.span
        let share = arrival != .inPlace ? StudioSheetMotion.eased(done, opening: link.opening) : done
        progress = link.from + (link.target - link.from) * share
        place()
        return true
    }

    /// How long the whole of a motion lasts for the way this sheet comes and goes.
    private func length(opening: Bool) -> Double {
        if motionReduced { return StudioSheetMotion.reducedDuration }
        switch arrival {
        case .rise, .atOnce: return StudioSheetMotion.duration(opening: opening, reduced: false)
        case .inPlace: return opening ? inPlaceSpans.arriving : inPlaceSpans.leaving
        }
    }

    private func settle(_ target: Double) {
        progress = target
        place()
        if target == 0 { Trace.mark("\(name) settled") }
        apply(.finished)
        if target >= 1, state == .open { onArrived?() }
    }

    func stopClock() {
        isTravelling = false
        guard tick != 0 else { return }
        tailscode_remove_tick(host, tick)
        tick = 0
    }

    private static func now() -> Double {
        Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
    }

    private var focusIsInPopover: Bool {
        guard let focused = tailscode_focused_widget(window) else { return false }
        return gtk_widget_get_ancestor(focused, gtk_popover_get_type()) != nil
    }

    private static let isoLeftTab: UInt32 = 0xFE20

    /// A key while the layer owns the keyboard. Core's rules come first — Ctrl+W closes the sheet
    /// before the window — then the content's chords that outrank Tab, then the focus trap, then the
    /// content's other keys. Nothing is ever handed to the conversation chord table: an unclaimed
    /// key goes on to whatever inside the sheet has focus, and no further.
    ///
    /// - Parameters:
    ///   - before: chords the content claims ahead of the focus trap.
    ///   - after: every other key the content claims, with the key value for the ones with no chord.
    func route(
        keyval: UInt32, state mask: UInt32, before: (KeyChord) -> Bool = { _ in false },
        after: (KeyChord, UInt32) -> Bool
    ) -> Bool {
        let inPopover = focusIsInPopover
        if keyval == Keymap.escape, inPopover { return false }
        guard let chord = KeyChord.canonical(keyval: keyval, state: mask) else {
            return handleTab(keyval: keyval, state: mask, inPopover: inPopover)
        }
        if StudioSheetKeys.closes(chord) {
            AppLog.write(.ui, "\(name) sheet close chord")
            dismiss()
            return true
        }
        if before(chord) { return true }
        if keyval == Keymap.tab || keyval == Self.isoLeftTab {
            return handleTab(keyval: keyval, state: mask, inPopover: inPopover)
        }
        return after(chord, keyval)
    }

    /// Tab cycles inside the sheet: it moves focus the way the toolkit would, and a Tab that would
    /// leave wraps to the other end instead.
    private func handleTab(keyval: UInt32, state mask: UInt32, inPopover: Bool) -> Bool {
        guard keyval == Keymap.tab || keyval == Self.isoLeftTab else { return false }
        let backward = keyval == Self.isoLeftTab || mask & KeyChord.shiftMask != 0
        let direction = backward ? GTK_DIR_TAB_BACKWARD : GTK_DIR_TAB_FORWARD
        if inPopover { return false }
        let moved = gtk_widget_child_focus(sheet, direction) != 0
        if StudioSheetTab.route(inPopover: inPopover, moved: moved) == .wrap {
            gtk_window_set_focus(ptr(window), nil)
            _ = gtk_widget_child_focus(sheet, direction)
        }
        return true
    }

    var sheetWidget: UnsafeMutablePointer<GtkWidget> { sheet }

    var windowWidget: UnsafeMutablePointer<GtkWidget> { window }

    var scrimWidget: UnsafeMutablePointer<GtkWidget> { scrim }

    var hostWidget: UnsafeMutablePointer<GtkWidget> { host }

    var scrimOpacity: Double { gtk_widget_get_opacity(scrim) }

    var isMoving: Bool { tick != 0 }

    /// Whether a motion's clock has begun: frames come at the display's pace and the sheet travels.
    private(set) var isTravelling = false
}
