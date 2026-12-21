import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The sidebar's card for the phone app (`PhoneOffer`), the Linux half of the Mac's: a dark stage
/// where a hand of phones shows what the phone does while nobody sits at this desk, the caption of
/// the phone in front, and one button that turns the card round to the App Store listing as a code
/// the phone's camera reads.
///
/// The hand moves while the pointer is over the card, for two turns when the card first shows and
/// for one whenever the window comes forward; the rest of the time it stands still and the stage
/// asks for no frames, because the sidebar is on screen all day. Its clock runs only while it
/// moves, so a hand that wakes carries on from where it stood.
final class PhoneOfferCard: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    /// Whether this desk reaches a machine of the person's own.
    var ownsMachine: () -> Bool = { false }
    /// How tall the sidebar the card stands in is.
    var sidebarHeight: () -> Int32 = { .max }
    /// Whether a hide still holds the card back.
    var resting: () -> Bool = { PhoneOffer.isResting(release: PhoneOfferCard.release) }
    /// Whether the person's machines heard from a phone running the app lately.
    var carriesPhone: () -> Bool = { PhoneOffer.carriesPhone() }
    /// Whether this process has asked the machines for phones yet.
    var looked: () -> Bool = { PhoneOffer.hasLooked }
    /// The machines asked for phones: each of the person's own, with the backend that reaches it.
    var machines: @Sendable () async -> [(id: String, backend: any CodingAgentBackend)] = {
        await MachineFeatures.servers()
            .filter { !$0.profile.id.hasPrefix(DemoWorld.profilePrefix) }
            .map { ($0.profile.id, $0.backend) }
    }

    /// This copy's release, which a hide rests through.
    static var release: String { BetaBadge.appVersion.release }

    private(set) var showsCode = false
    private(set) var isShown = false
    private(set) var front: PhoneOffer.Stop = .approve
    private let stage: UnsafeMutablePointer<GtkWidget>
    private let faces: UnsafeMutablePointer<GtkWidget>
    private let captions: UnsafeMutablePointer<GtkWidget>
    private let byline: UnsafeMutablePointer<GtkWidget>
    private let price: UnsafeMutablePointer<GtkWidget>
    private var copyButton: UnsafeMutablePointer<GtkWidget>?
    private var inks = PhoneInks.current
    private var phones: [OpaquePointer] = []
    private var phonesDrawnFor: (themeID: String, scale: Int, height: Double)?
    private var handTime = 0.0
    private var lastStep: Double?
    private var runUntil: Double?
    private var lastPainted = 0.0
    private var hovered = false
    private var hasShown = false
    private var insisted = false
    private lazy var motion = RepeatingMotion(followsShed: false) { [weak self] in self?.step() }

    static let band = 132.0
    private static let codeSide: Int32 = 148
    private static let leastCodeSide: Int32 = 96
    private static let arrival = PhoneFan.cycle * 2 + PhoneFan.move
    private static let comeForward = PhoneFan.move + 0.4

    init() {
        widget = gtk_overlay_new()!
        Gtk.addClass(widget, "phone-offer")
        gtk_widget_set_overflow(widget, GTK_OVERFLOW_HIDDEN)
        gtk_widget_set_visible(widget, 0)
        tailscode_set_accessible_label(widget, PhoneOffer.title)

        stage = gtk_drawing_area_new()!
        gtk_widget_set_can_target(stage, 0)
        gtk_widget_set_can_focus(stage, 0)
        tailscode_set_accessible_hidden(stage, 1)
        gtk_overlay_set_child(op(widget), stage)

        faces = gtk_stack_new()!
        gtk_stack_set_transition_type(op(faces), GTK_STACK_TRANSITION_TYPE_CROSSFADE)
        gtk_stack_set_transition_duration(op(faces), 240)
        gtk_stack_set_hhomogeneous(op(faces), 1)
        gtk_stack_set_vhomogeneous(op(faces), 1)
        captions = gtk_stack_new()!
        gtk_stack_set_transition_type(op(captions), GTK_STACK_TRANSITION_TYPE_CROSSFADE)
        gtk_stack_set_transition_duration(op(captions), 360)
        gtk_stack_set_vhomogeneous(op(captions), 1)
        byline = Gtk.label("", css: "phone-offer-byline", wrap: true, selectable: false)
        price = Gtk.label("", css: "phone-offer-byline", wrap: true, selectable: false)
        gtk_overlay_add_overlay(op(widget), faces)
        gtk_overlay_set_measure_overlay(op(widget), faces, 1)
        Self.fillCard(widget, with: faces)

        buildFront()
        buildCode()
        buildClose()
        installPainter()
        RepeatingMotion.watch(stage) { [weak self] in Gtk.onMain { [weak self] in self?.motionMayHaveChanged() } }
        Gtk.onPointer(
            widget,
            move: { [weak self] _, _ in Gtk.onMain { [weak self] in self?.pointerCame() } },
            leave: { [weak self] in Gtk.onMain { [weak self] in self?.pointerLeft() } })
        NotificationCenter.default.addObserver(forName: PhoneOffer.didChange, object: nil, queue: nil) {
            [weak self] _ in
            SettingsFile.capture()
            Gtk.onMain { [weak self] in self?.refresh() }
        }
    }

    /// Shows the card when `PhoneOffer` says it is due, or since the menu's door brought it, and
    /// hides it otherwise.
    func refresh() {
        let due =
            insisted
            || PhoneOffer.isShown(
                resting: resting(), carriesPhone: carriesPhone(), looked: looked(), ownsMachine: ownsMachine(),
                anotherCardShown: false, sidebarHeight: Double(sidebarHeight()))
        gtk_label_set_text(op(byline), PhoneOffer.byline(ownsPro: false))
        gtk_label_set_text(op(price), PhoneOffer.price(ownsPro: false))
        guard due != isShown else { return }
        isShown = due
        gtk_widget_set_visible(widget, due ? 1 : 0)
        if due {
            wake(for: hasShown ? Self.comeForward : Self.arrival)
            hasShown = true
        } else {
            rest()
            if showsCode { turn(toCode: false) }
        }
    }

    /// The menu's door: brings the card back whatever its rest, the sidebar's height or the
    /// machines, and turns it round to the code, until its close button rests it again.
    func present() {
        insisted = true
        refresh()
        showCode()
    }

    /// Rests the card, from its close button.
    func hide() {
        insisted = false
        PhoneOffer.hide(release: Self.release)
    }

    /// Asks the machines whether a phone of the person's carries the app, which keeps the card
    /// away for good; Core keeps it to a change of machines or once an hour.
    func lookForPhones() {
        let machines = machines
        Task.detached { await PhoneOffer.lookForPhones(on: await machines()) }
    }

    func showCode() {
        turn(toCode: true)
    }

    func showStage() {
        turn(toCode: false)
    }

    /// The window came forward: the hand moves along by one phone, or, on a desk that asks for no
    /// movement, the next phone simply stands in front.
    func cameForward() {
        lookForPhones()
        guard isShown, !showsCode, lastStep == nil else { return }
        let next = ((handTime / PhoneFan.cycle).rounded(.down) + 1) * PhoneFan.cycle
        guard RepeatingMotion.deskAllows else {
            handTime = next
            settleCaption()
            gtk_widget_queue_draw(stage)
            return
        }
        handTime = next - PhoneFan.move
        wake(for: Self.comeForward)
    }

    private func buildFront() {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        let room = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_size_request(room, -1, Int32(Self.band))
        gtk_widget_set_cursor_from_name(room, "pointer")
        Gtk.onRelease(room) { [weak self] in Gtk.onMain { [weak self] in self?.showCode() } }
        gtk_box_append(ptr(column), room)
        for stop in PhoneOffer.Stop.allCases {
            let line = Gtk.label(stop.caption, css: "phone-offer-caption", wrap: true, selectable: false)
            gtk_label_set_lines(op(line), 3)
            gtk_label_set_ellipsize(op(line), PANGO_ELLIPSIZE_END)
            gtk_label_set_yalign(op(line), 0)
            gtk_stack_add_named(op(captions), line, stop.rawValue)
        }
        Gtk.margins(captions, top: 2, bottom: 0, leading: 14, trailing: 14)
        gtk_box_append(ptr(column), captions)
        Gtk.margins(byline, top: 4, bottom: 0, leading: 14, trailing: 14)
        gtk_box_append(ptr(column), byline)
        let get = Gtk.button(PhoneOffer.action, css: ["phone-offer-get"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.showCode() }
        }
        if let child = gtk_button_get_child(ptr(get)) { gtk_label_set_ellipsize(op(child), PANGO_ELLIPSIZE_END) }
        Gtk.margins(get, top: 12, bottom: 14, leading: 14, trailing: 14)
        gtk_widget_set_vexpand(get, 1)
        gtk_widget_set_valign(get, GTK_ALIGN_END)
        gtk_box_append(ptr(column), get)
        gtk_stack_add_named(op(faces), column, "stage")
    }

    private func buildCode() {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        gtk_widget_set_valign(column, GTK_ALIGN_CENTER)
        Gtk.margins(column, top: 12, bottom: 12, leading: 14, trailing: 14)
        let plate = gtk_drawing_area_new()!
        gtk_widget_set_size_request(plate, Self.leastCodeSide, Self.codeSide)
        tailscode_set_accessible_label(plate, PhoneOffer.codeLabel)
        gtk_drawing_area_set_draw_func(
            ptr(plate),
            { _, cr, width, height, _ in
                guard let cr else { return }
                let side = Double(min(width, height))
                cairo_save(cr)
                cairo_translate(cr, ((Double(width) - side) / 2).rounded(), ((Double(height) - side) / 2).rounded())
                PhonePaint.code(cr, side: side)
                cairo_restore(cr)
            }, nil, nil)
        gtk_box_append(ptr(column), plate)
        let scan = Gtk.label(PhoneOffer.scan, css: "phone-offer-scan", wrap: true, selectable: false)
        gtk_label_set_xalign(op(scan), 0.5)
        gtk_label_set_justify(op(scan), GTK_JUSTIFY_CENTER)
        Gtk.margins(scan, top: 6, bottom: 0, leading: 0, trailing: 0)
        gtk_box_append(ptr(column), scan)
        gtk_label_set_xalign(op(price), 0.5)
        gtk_box_append(ptr(column), price)
        let buttons = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_box_set_homogeneous(ptr(buttons), 1)
        Gtk.margins(buttons, top: 8, bottom: 0, leading: 0, trailing: 0)
        let copy = Gtk.button(Localized.text("Copy Link"), css: ["phone-offer-quiet"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.copyLink() }
        }
        copyButton = copy
        let done = Gtk.button(Localized.text("Done"), css: ["phone-offer-quiet"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.showStage() }
        }
        for button in [copy, done] {
            if let child = gtk_button_get_child(ptr(button)) { gtk_label_set_ellipsize(op(child), PANGO_ELLIPSIZE_END) }
            gtk_box_append(ptr(buttons), button)
        }
        gtk_box_append(ptr(column), buttons)
        gtk_stack_add_named(op(faces), column, "code")
    }

    private func buildClose() {
        let close = gtk_button_new_from_icon_name("window-close-symbolic")!
        for name in ["flat", "circular", "phone-offer-close"] { Gtk.addClass(close, name) }
        gtk_widget_set_halign(close, GTK_ALIGN_END)
        gtk_widget_set_valign(close, GTK_ALIGN_START)
        Gtk.margins(close, top: 6, bottom: 0, leading: 0, trailing: 6)
        Tip.set(close, PhoneOffer.hideAction)
        tailscode_set_accessible_label(close, PhoneOffer.hideAction)
        Gtk.connect(UnsafeMutableRawPointer(close), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.hide() }
        }
        gtk_overlay_add_overlay(op(widget), close)
    }

    /// Gives the faces exactly the card's room. The overlay would otherwise make them as tall as
    /// they are at their narrowest, where every wrapping line wraps the most, and the card would
    /// cut off the foot of the taller face. Its data is the faces' widget, which GTK owns, so it is
    /// connected with no destroy notify: `tailscode_connect` would release it as a Swift box.
    private static func fillCard(_ overlay: UnsafeMutablePointer<GtkWidget>, with faces: UnsafeMutablePointer<GtkWidget>) {
        let callback:
            @convention(c) (
                UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, UnsafeMutablePointer<GdkRectangle>?,
                UnsafeMutableRawPointer?
            ) -> gboolean = { overlay, child, room, faces in
                guard let overlay, let room, child == faces else { return 0 }
                let card = overlay.assumingMemoryBound(to: GtkWidget.self)
                room.pointee = GdkRectangle(
                    x: 0, y: 0, width: gtk_widget_get_width(card), height: gtk_widget_get_height(card))
                return 1
            }
        g_signal_connect_data(
            overlay, "get-child-position", unsafeBitCast(callback, to: GCallback.self), faces, nil, GConnectFlags(rawValue: 0))
    }

    private func installPainter() {
        let held = Unmanaged.passRetained(self).toOpaque()
        gtk_drawing_area_set_draw_func(
            ptr(stage),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                Unmanaged<PhoneOfferCard>.fromOpaque(raw).takeUnretainedValue()
                    .paint(cr, width: Double(width), height: Double(height))
            }, held,
            { raw in
                guard let raw else { return }
                Unmanaged<PhoneOfferCard>.fromOpaque(raw).release()
            })
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        let ground = inks.ground
        ground.set(cr)
        cairo_paint(cr)
        let phoneHeight = (Self.band * 0.86 * 0.94).rounded()
        PhonePaint.stage(
            cr, width: width, height: height, band: Self.band, time: handTime, inks: inks,
            phones: phones(height: phoneHeight), phoneHeight: phoneHeight, alpha: showsCode ? 0.35 : 1)
    }

    /// The phones as pictures for this theme and display, painted again only when either changes.
    private func phones(height: Double) -> [OpaquePointer] {
        let scale = max(1, Int(gtk_widget_get_scale_factor(stage)))
        let current = PhoneInks.current
        if current != inks { inks = current }
        if let drawn = phonesDrawnFor, drawn.themeID == inks.themeID, drawn.scale == scale, drawn.height == height,
            !phones.isEmpty
        {
            return phones
        }
        phones.forEach { cairo_surface_destroy($0) }
        phones = PhoneOffer.Stop.allCases.compactMap {
            PhonePaint.phone($0, inks: inks, height: height, scale: scale)
        }
        phonesDrawnFor = (inks.themeID, scale, height)
        return phones
    }

    private func copyLink() {
        Gtk.copyToClipboard(PhoneOffer.listing)
        guard let copyButton else { return }
        gtk_button_set_label(ptr(copyButton), Localized.text("Copied"))
        Gtk.after(1600) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let button = self?.copyButton else { return }
                gtk_button_set_label(ptr(button), Localized.text("Copy Link"))
            }
        }
    }

    private func turn(toCode: Bool) {
        guard toCode != showsCode, isShown || !toCode else { return }
        showsCode = toCode
        gtk_stack_set_visible_child_name(op(faces), toCode ? "code" : "stage")
        if toCode {
            rest()
        } else {
            wake(for: Self.comeForward)
        }
        gtk_widget_queue_draw(stage)
    }

    private func pointerCame() {
        guard !hovered else { return }
        hovered = true
        wake(for: nil)
    }

    private func pointerLeft() {
        hovered = false
        if lastStep != nil { runUntil = Self.now }
    }

    /// Lets the hand move, for `seconds` or, with none, until the pointer leaves.
    private func wake(for seconds: Double?) {
        guard isShown, !showsCode else { return }
        runUntil = seconds.map { Self.now + $0 }
        guard lastStep == nil else { return }
        lastStep = Self.now
        guard motion.lay(on: stage, meaning: .turning) else {
            lastStep = nil
            gtk_widget_queue_draw(stage)
            return
        }
    }

    /// Stops the hand where it stands and asks for no more frames.
    private func rest() {
        motion.lift()
        lastStep = nil
        runUntil = nil
        gtk_widget_queue_draw(stage)
    }

    private func motionMayHaveChanged() {
        guard lastStep != nil, !RepeatingMotion.deskAllows else { return }
        rest()
    }

    /// One frame of the hand at the tempo everything that moves here keeps, stopping once its time
    /// is up and it stands on a phone rather than between two.
    private func step() {
        let now = Self.now
        if let lastStep { handTime += min(max(now - lastStep, 0), 0.1) }
        lastStep = now
        settleCaption()
        if !hovered, let runUntil, now >= runUntil, !PhoneFan.isMoving(at: handTime) {
            rest()
            return
        }
        guard ActivityTuning.wantsFrame(at: now, lastDrawn: lastPainted) else { return }
        lastPainted = now
        gtk_widget_queue_draw(stage)
    }

    /// Puts the caption of the phone in front, or on its way there, on the card's line.
    private func settleCaption() {
        let count = PhoneOffer.Stop.allCases.count
        let ahead = PhoneFan.front(of: count, at: PhoneFan.phase(at: handTime))
        let stop = PhoneOffer.Stop.allCases[ahead]
        guard stop != front else { return }
        front = stop
        gtk_stack_set_visible_child_name(op(captions), stop.rawValue)
    }

    private static var now: Double { Double(g_get_monotonic_time()) / 1_000_000 }

    deinit {
        phones.forEach { cairo_surface_destroy($0) }
    }

    /// What the self-test reads: whether the hand is asking for frames.
    var isMoving: Bool { lastStep != nil }

    var visibleCaption: String? {
        guard let name = gtk_stack_get_visible_child_name(op(captions)) else { return nil }
        return PhoneOffer.Stop(rawValue: String(cString: name))?.caption
    }

    var visibleFace: String? {
        gtk_stack_get_visible_child_name(op(faces)).map { String(cString: $0) }
    }

    /// Moves the hand on by `seconds` as if it had been moving, for a picture of any phone in front.
    func pose(at seconds: Double) {
        handTime = seconds
        settleCaption()
        gtk_widget_queue_draw(stage)
    }
}

extension MainWindow {
    /// `phonecard=show|code|stage|<seconds>`: stands the phone card in the sidebar whatever the
    /// machines, turns it to the code or back, or poses the hand as it stands that many seconds in.
    func drivePhoneCard(_ argument: String) {
        switch argument {
        case "show":
            phoneCard.present()
            phoneCard.showStage()
        case "code": phoneCard.present()
        case "stage": phoneCard.showStage()
        default:
            guard let seconds = Double(argument) else { return }
            phoneCard.pose(at: seconds)
        }
        FileHandle.standardOutput.write(
            Data("PHONECARD shown=\(phoneCard.isShown) face=\(phoneCard.visibleFace ?? "-")\n".utf8))
    }
}
