import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The live stage at the top of the Power page: a small window with an agent in its list, the same
/// one at the head of its chat and a prompt box to send from, all drawn by the very widgets the app
/// draws them with. A level picked is answered by the box and the window as in a chat, Send lifts
/// the agent out to transform inside it, and a control let go is played on it, so every choice on
/// the page is seen before it is met.
final class PowerStage: @unchecked Sendable {
    let root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
    private let card = gtk_overlay_new()!
    private let chat = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    /// The part of the chat over its box, which the agent powers up in so its name is called out clear
    /// of the box's words.
    private let air = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let head = AgentsFace(size: .header)
    private let row = AgentsFace(size: .list)
    private let box = gtk_overlay_new()!
    private let level = Gtk.label("", css: "power-stage-level", selectable: false)
    private let name = Gtk.label("", css: "power-stage-name", selectable: false)
    private let aura = AuraPainter()
    private let shifts = AuraShiftStage()
    private var picks: [UnsafeMutablePointer<GtkWidget>] = []
    private var nameClass: String?
    private var picking = false
    /// The level the box stands at, which the next send goes out at.
    private(set) var tier = PowerTier.top
    /// Told of every level picked, for whatever else on the page shows one.
    var onPick: (@Sendable (PowerTier) -> Void)?

    static let corners = 14.0
    private static let seed = "power-stage"

    init() {
        Gtk.addClass(root, "power-stage")
        let clamp = adw_clamp_new()!
        adw_clamp_set_maximum_size(op(UnsafeMutableRawPointer(clamp)), 720)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        gtk_box_append(ptr(column), card)
        gtk_box_append(ptr(column), pickRow())
        gtk_box_append(ptr(column), Gtk.label(PowerBoard.Words.stage, css: "power-stage-hint", wrap: true, selectable: false))
        adw_clamp_set_child(op(UnsafeMutableRawPointer(clamp)), column)
        gtk_box_append(ptr(root), clamp)
        buildCard()
        shifts.surface = surface
        for face in [head, row] { show(face, at: tier) }
        aura.wear(tier)
        say()
    }

    /// Everything on the stage as power is set now, at once, for a hand still on a control.
    func refresh() {
        PowerStylesheet.settle()
        aura.dress()
        head.dress()
        row.dress()
        say()
    }

    /// Stands the agent there in the icon it wears now.
    func wear() {
        for face in [head, row] { show(face, at: tier) }
    }

    func pick(_ next: PowerTier) {
        guard next != tier else { return }
        let old = tier
        tier = next
        aura.wear(next)
        answer(from: old)
        light(next)
        say()
        onPick?(next)
    }

    /// Sends the message on the stage: its agent powers up from rest to the level picked, however
    /// often it is asked. `heard` plays the sound of it whether or not the sounds are on.
    func send(heard: Bool = false) {
        let power = Power.current
        for face in [head, row] { show(face, at: tier) }
        let move = power.moment(from: .rest, to: tier)
        if let move {
            TransformationStage.play(
                move, from: box, aura: aura,
                lift: TransformationLift.Face(
                    view: head, before: PowerBoard.crest(.rest), after: PowerBoard.crest(tier),
                    icon: PowerBoard.working, seed: Self.seed, pane: air),
                on: surface)
        }
        if heard, move?.sound == nil { AuraSpeaker.shared.play(power.sounded(tier)) }
    }

    /// Plays what a control that was let go turned; one whose area stands on the stage the whole
    /// time has already been seen.
    func play(_ trial: PowerBoard.Trial?) {
        switch trial {
        case .pick: answer(from: .rest)
        case .send: send()
        case .hear, nil: break
        }
    }

    /// Whether the ring round the stage's box is lit, and what its agent wears, for the harness.
    var isRingLit: Bool { aura.isActive }
    var wornTier: PowerTier? { head.crest?.tier }
    /// The name beside the level, for the harness.
    var shownName: String {
        gtk_widget_get_visible(name) == 0 ? "" : gtk_label_get_text(op(name)).map { String(cString: $0) } ?? ""
    }

    /// The card stands for the window here: light races its edge and it takes the blows.
    private var surface: TransformationStage.Surface { .init(overlay: card, corners: Self.corners) }

    private func answer(from old: PowerTier) {
        guard let shift = Power.current.shift(from: old, to: tier, moved: true) else { return }
        shifts.answer(shift, from: old, box: box, aura: aura)
    }

    private func show(_ face: AgentsFace, at tier: PowerTier) {
        face.show(PowerBoard.crest(tier), icon: PowerBoard.working, settled: false, seed: Self.seed, finishedAt: nil)
    }

    /// The level beside the box, as its effort is asked for, and what the style calls it.
    private func say() {
        gtk_label_set_text(op(level), PowerBoard.levels.first { $0.tier == tier }?.effort ?? "")
        let called = Power.current.title(tier)
        gtk_label_set_text(op(name), called ?? "")
        gtk_widget_set_visible(name, called == nil ? 0 : 1)
        if let nameClass { Gtk.removeClass(name, nameClass) }
        let worn = PowerStylesheet.nameClass(tier)
        Gtk.addClass(name, worn)
        nameClass = worn
        for (pick, entry) in zip(picks, PowerBoard.levels) {
            tailscode_set_accessible_label(
                pick, [entry.effort, Power.current.title(entry.tier)].compactMap { $0 }.joined(separator: ", "))
        }
    }

    private func light(_ tier: PowerTier) {
        guard let index = PowerBoard.levels.firstIndex(where: { $0.tier == tier }), picks.indices.contains(index) else { return }
        picking = true
        gtk_toggle_button_set_active(ptr(picks[index]), 1)
        picking = false
    }

    private func pickRow() -> UnsafeMutablePointer<GtkWidget> {
        let strip = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(strip, "linked")
        gtk_box_set_homogeneous(ptr(strip), 1)
        for entry in PowerBoard.levels {
            let button = gtk_toggle_button_new_with_label(entry.effort)!
            Gtk.addClass(button, "power-stage-pick")
            if let first = picks.first { gtk_toggle_button_set_group(ptr(button), ptr(first)) }
            if entry.tier == tier { gtk_toggle_button_set_active(ptr(button), 1) }
            let held = Gtk.WeakWidget(button), chosen = entry.tier
            Gtk.onNotify(UnsafeMutableRawPointer(button), property: "active") { [weak self] in
                guard let self, !self.picking, let button = held.widget,
                    gtk_toggle_button_get_active(ptr(button)) != 0
                else { return }
                self.pick(chosen)
            }
            gtk_box_append(ptr(strip), button)
            picks.append(button)
        }
        return strip
    }

    /// The window in miniature: a list with the agent's row lit among others, and its chat with the
    /// words drawn as bars, so nothing on it reads as something to answer.
    private func buildCard() {
        Gtk.addClass(card, "power-stage-card")
        gtk_widget_set_overflow(card, GTK_OVERFLOW_HIDDEN)
        let scene = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_size_request(scene, -1, 244)
        gtk_box_append(ptr(scene), list())
        gtk_widget_set_hexpand(chat, 1)
        gtk_widget_set_vexpand(air, 1)
        gtk_box_append(ptr(scene), chat)

        let bar = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        Gtk.addClass(bar, "power-stage-bar")
        gtk_widget_set_valign(head.widget, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(bar), head.widget)
        gtk_box_append(ptr(bar), Self.words(132))
        gtk_box_append(ptr(chat), air)
        gtk_box_append(ptr(air), bar)
        let room = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        gtk_widget_set_vexpand(room, 1)
        Gtk.margins(room, top: 16, leading: 16, trailing: 16)
        for width in [250, 310, 190] as [Int32] { gtk_box_append(ptr(room), Self.words(width)) }
        gtk_box_append(ptr(air), room)
        gtk_box_append(ptr(chat), promptBox())
        gtk_overlay_set_child(op(card), WindowSway.hold(scene))
    }

    private func list() -> UnsafeMutablePointer<GtkWidget> {
        let list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.addClass(list, "power-stage-list")
        gtk_widget_set_size_request(list, 196, -1)
        let lit = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        Gtk.addClass(lit, "power-stage-row")
        gtk_widget_set_valign(row.widget, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(lit), row.widget)
        gtk_box_append(ptr(lit), Self.lines(96, 64))
        gtk_box_append(ptr(list), lit)
        for (first, second) in [(82, 104), (108, 56), (74, 90)] as [(Int32, Int32)] {
            let other = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
            Gtk.addClass(other, "power-stage-other")
            let mark = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
            Gtk.addClass(mark, "power-stage-mark")
            gtk_widget_set_valign(mark, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(other), mark)
            gtk_box_append(ptr(other), Self.lines(first, second))
            gtk_box_append(ptr(list), other)
        }
        return list
    }

    private func promptBox() -> UnsafeMutablePointer<GtkWidget> {
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(line, "power-stage-box")
        for label in [level, name] {
            gtk_widget_set_valign(label, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(line), label)
        }
        let room = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        gtk_widget_set_hexpand(room, 1)
        gtk_box_append(ptr(line), room)
        let send = Gtk.button(PowerBoard.Words.send, css: ["suggested-action", "power-stage-send"]) { [weak self] in
            self?.send()
        }
        gtk_widget_set_valign(send, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(line), send)
        gtk_overlay_set_child(op(box), line)
        gtk_overlay_add_overlay(op(box), aura.widget)
        Gtk.margins(box, bottom: 14, leading: 14, trailing: 14)
        return box
    }

    private static func words(_ width: Int32) -> UnsafeMutablePointer<GtkWidget> {
        let bar = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
        Gtk.addClass(bar, "power-stage-words")
        gtk_widget_set_size_request(bar, width, 7)
        gtk_widget_set_halign(bar, GTK_ALIGN_START)
        gtk_widget_set_valign(bar, GTK_ALIGN_CENTER)
        return bar
    }

    private static func lines(_ first: Int32, _ second: Int32) -> UnsafeMutablePointer<GtkWidget> {
        let lines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_widget_set_valign(lines, GTK_ALIGN_CENTER)
        for width in [first, second] { gtk_box_append(ptr(lines), words(width)) }
        return lines
    }
}
